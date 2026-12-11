import Foundation
import Synchronization

/// First byte of every frame on the wire.
enum FrameType: UInt8 {
    /// Noise IK message 1 (iPhone/iPad → Mac).
    case handshakeInit = 0x01
    /// Noise IK message 2 (Mac → iPhone/iPad).
    case handshakeResponse = 0x02
    /// `0x03 ‖ counter (8, big-endian) ‖ ChaCha20-Poly1305 ciphertext ‖ tag`.
    case transport = 0x03
}

public enum SecureChannelError: Error, Sendable, Equatable, CustomStringConvertible {
    case unexpectedCounter(expected: UInt64, received: UInt64)
    case malformedFrame
    case decryptionFailed
    case closed

    public var description: String {
        switch self {
        case .unexpectedCounter(let expected, let received): "Replayed or reordered frame (expected #\(expected), got #\(received))"
        case .malformedFrame: "Malformed encrypted frame"
        case .decryptionFailed: "Message authentication failed"
        case .closed: "Secure channel closed"
        }
    }
}

/// An authenticated, encrypted, replay-protected channel made by `SecureHandshake`.
///
/// Each frame carries a 64-bit counter that must be exactly the next one expected; it is also
/// the nonce and part of the associated data. `send` is thread-safe and keeps call order.
public final class SecureChannel: Sendable {
    public let remoteStaticKey: Data
    public let handshakeHash: Data
    public let transport: any FrameTransport

    private struct SendState {
        var cipher: NoiseCipherState
        var counter: UInt64 = 0
        var closed = false
    }

    private struct ReceiveState {
        var cipher: NoiseCipherState
        var counter: UInt64 = 0
    }

    private let sendState: Mutex<SendState>
    private let receiveState: Mutex<ReceiveState>

    init(transport: any FrameTransport, keys: NoiseTransportKeys) {
        self.transport = transport
        remoteStaticKey = keys.remoteStaticKey
        handshakeHash = keys.handshakeHash
        sendState = Mutex(SendState(cipher: keys.send))
        receiveState = Mutex(ReceiveState(cipher: keys.receive))
    }

    /// Bytes handed to the socket that haven't left yet.
    public var queuedBytes: Int { transport.queuedBytes }

    public func send(_ plaintext: Data) throws {
        try sendState.withLock { state in
            guard !state.closed else { throw SecureChannelError.closed }
            var header = Data([FrameType.transport.rawValue])
            withUnsafeBytes(of: state.counter.bigEndian) { header.append(contentsOf: $0) }
            let ciphertext = try state.cipher.encrypt(associatedData: header, plaintext: plaintext)
            state.counter += 1
            // Inside the lock, so frames reach the socket in counter order.
            transport.send(header + ciphertext)
        }
    }

    public func receive() async throws -> Data {
        let frame = try await transport.receive()
        guard frame.count >= 9 + Noise.tagLength, frame.first == FrameType.transport.rawValue else {
            throw SecureChannelError.malformedFrame
        }
        let bytes = Data(frame)
        let header = Data(bytes.prefix(9))
        let counter = header.dropFirst().reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        return try receiveState.withLock { state in
            guard counter == state.counter else {
                throw SecureChannelError.unexpectedCounter(expected: state.counter, received: counter)
            }
            do {
                let plaintext = try state.cipher.decrypt(associatedData: header, ciphertext: Data(bytes.dropFirst(9)))
                state.counter += 1
                return plaintext
            } catch {
                throw SecureChannelError.decryptionFailed
            }
        }
    }

    public func close() {
        sendState.withLock { $0.closed = true }
        transport.close()
    }

    public var isClosed: Bool { sendState.withLock { $0.closed } }
}
