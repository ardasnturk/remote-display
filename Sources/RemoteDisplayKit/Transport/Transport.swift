import Foundation
import Network
import Synchronization

/// Moves whole frames in order. Sending never waits: frames are queued on the socket in call
/// order, and `queuedBytes` says how much hasn't left yet, so the video sender can back off.
public protocol FrameTransport: Sendable {
    func send(_ frame: Data)
    func receive() async throws -> Data
    func close()
    var queuedBytes: Int { get }
    var peerDescription: String { get }
}

public enum TransportError: Error, Sendable, Equatable, CustomStringConvertible {
    case closed
    case frameTooLarge(Int)
    case failed(String)

    public var description: String {
        switch self {
        case .closed: "The connection closed."
        case .frameTooLarge(let size): "A frame of \(size) bytes is too large."
        case .failed(let reason): reason
        }
    }
}

/// `length (UInt32, big-endian) ‖ frame` over a TCP `NWConnection`.
public final class TCPFrameTransport: FrameTransport {
    public static let maximumFrame = 16 * 1024 * 1024

    public let connection: NWConnection
    public let peerDescription: String
    private let closed = Atomic<Bool>(false)
    private let queued = Atomic<Int>(0)
    private let failure = Mutex<TransportError?>(nil)

    /// Wraps a connection that is already `.ready`.
    public init(connection: NWConnection) {
        self.connection = connection
        peerDescription = "\(connection.endpoint)"
    }

    /// Connects to `host:port`; throws if it isn't ready within `timeout` seconds.
    public static func connect(host: String, port: UInt16, timeout: Double = 6) async throws -> TCPFrameTransport {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw TransportError.failed("Invalid port") }
        return try await connect(to: .hostPort(host: NWEndpoint.Host(host), port: nwPort), timeout: timeout)
    }

    public static func connect(to endpoint: NWEndpoint, timeout: Double = 6) async throws -> TCPFrameTransport {
        let connection = NWConnection(to: endpoint, using: parameters(timeout: timeout))
        try await ready(connection, timeout: timeout)
        return TCPFrameTransport(connection: connection)
    }

    /// TCP without Nagle, marked as interactive video.
    public static func parameters(timeout: Double = 6) -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = Int(timeout.rounded(.up))
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        tcp.keepaliveInterval = 3
        tcp.keepaliveCount = 3
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.serviceClass = .interactiveVideo
        return parameters
    }

    /// Starts `connection` and waits for `.ready`.
    public static func ready(_ connection: NWConnection, timeout: Double = 6, terminated: (@Sendable () -> Void)? = nil) async throws {
        let once = ResumeOnce<Void>()
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready: once.resume(with: .success(()))
            case .failed(let error):
                once.resume(with: .failure(TransportError.failed(error.localizedDescription)))
                terminated?()
            case .waiting(let error): once.resume(with: .failure(TransportError.failed(error.localizedDescription)))
            case .cancelled:
                once.resume(with: .failure(TransportError.closed))
                terminated?()
            default: break
            }
        }
        connection.start(queue: DispatchQueue(label: "remotedisplay.connection", qos: .userInteractive))
        Task {
            try? await Task.sleep(for: .seconds(timeout))
            if once.resume(with: .failure(TimeoutError())) { connection.cancel() }
        }
        do {
            // Given up when another address answered first: waiting for the timeout would delay that one.
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { once.install($0) }
            } onCancel: {
                once.resume(with: .failure(CancellationError()))
            }
        } catch {
            connection.cancel()
            throw error
        }
    }

    public var queuedBytes: Int { queued.load(ordering: .relaxed) }

    public func send(_ frame: Data) {
        guard !closed.load(ordering: .relaxed) else { return }
        var header = Data(count: 4)
        let length = UInt32(frame.count).bigEndian
        withUnsafeBytes(of: length) { header.replaceSubrange(0..<4, with: $0) }
        let size = frame.count + 4
        queued.add(size, ordering: .relaxed)
        connection.batch {
            connection.send(content: header, completion: .idempotent)
            connection.send(content: frame, completion: .contentProcessed { [self] error in
                self.queued.subtract(size, ordering: .relaxed)
                if let error {
                    self.failure.withLock { $0 = $0 ?? .failed(error.localizedDescription) }
                    self.close()
                }
            })
        }
    }

    public func receive() async throws -> Data {
        let header = try await read(exactly: 4)
        let length = header.reduce(0) { ($0 << 8) | Int($1) }
        guard length <= Self.maximumFrame else {
            close()
            throw TransportError.frameTooLarge(length)
        }
        return length == 0 ? Data() : try await read(exactly: length)
    }

    private func read(exactly count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { [self] data, _, isComplete, error in
                if let data, data.count == count {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: TransportError.failed(error.localizedDescription))
                } else {
                    _ = isComplete
                    continuation.resume(throwing: self.failure.withLock { $0 } ?? TransportError.closed)
                }
            }
        }
    }

    public func close() {
        guard !closed.exchange(true, ordering: .relaxed) else { return }
        connection.cancel()
    }
}

/// Two connected in-memory ends, for tests.
public final class MemoryFrameTransport: FrameTransport {
    private struct State {
        var frames: [Data] = []
        var waiter: CheckedContinuation<Data, Error>?
        var closed = false
    }

    private let state = Mutex(State())
    private let peer = Mutex<MemoryFrameTransport?>(nil)
    public let peerDescription = "memory"
    public var queuedBytes: Int { 0 }

    public static func pair() -> (MemoryFrameTransport, MemoryFrameTransport) {
        let left = MemoryFrameTransport()
        let right = MemoryFrameTransport()
        left.peer.withLock { $0 = right }
        right.peer.withLock { $0 = left }
        return (left, right)
    }

    private func deliver(_ frame: Data) {
        let waiter = state.withLock { state -> CheckedContinuation<Data, Error>? in
            guard !state.closed else { return nil }
            if let waiter = state.waiter {
                state.waiter = nil
                return waiter
            }
            state.frames.append(frame)
            return nil
        }
        waiter?.resume(returning: frame)
    }

    private func finish() {
        let waiter = state.withLock { state -> CheckedContinuation<Data, Error>? in
            state.closed = true
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(throwing: TransportError.closed)
    }

    public func send(_ frame: Data) {
        peer.withLock { $0 }?.deliver(frame)
    }

    public func receive() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let result = state.withLock { state -> Result<Data, Error>? in
                if !state.frames.isEmpty { return .success(state.frames.removeFirst()) }
                if state.closed { return .failure(TransportError.closed) }
                state.waiter = continuation
                return nil
            }
            if let result { continuation.resume(with: result) }
        }
    }

    public func close() {
        finish()
        let other = peer.withLock { peer -> MemoryFrameTransport? in
            defer { peer = nil }
            return peer
        }
        other?.finish()
    }
}
