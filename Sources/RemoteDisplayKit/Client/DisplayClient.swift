import Foundation
import Network
import Synchronization

/// A Mac this device has paired with.
public struct PairedMac: Sendable, Hashable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var publicKey: Data
    public var addresses: [HostAddress]
    public var port: Int
    public var pairedAt: Date
    /// The Mac's product name, once it has said so.
    public var model: String?
    /// The way chosen on this device; nil means automatic.
    public var route: ConnectionRoute?
    /// What it last said about itself, and when.
    public var health: MacHealth?
    public var healthDate: Date?
    public var lastSeen: Date?

    public init(id: String, name: String, publicKey: Data, addresses: [HostAddress], port: Int, pairedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.publicKey = publicKey
        self.addresses = addresses
        self.port = port
        self.pairedAt = pairedAt
    }

    /// What to draw for this Mac. Its name often says it when an older Mac doesn't send its model.
    public var kind: MacKind { MacKind(model: model ?? name) }

    /// The part of the model that tells it from others: "14-inch, Nov 2024".
    public var modelDetail: String? {
        guard let model, let open = model.firstIndex(of: "("), let close = model.lastIndex(of: ")"), open < close else { return nil }
        return String(model[model.index(after: open)..<close])
    }

    /// Takes over what this device keeps about the Mac, which a fresh pairing or connection doesn't know.
    public mutating func keepNotes(of saved: PairedMac?) {
        model = model ?? saved?.model
        health = health ?? saved?.health
        healthDate = healthDate ?? saved?.healthDate
        lastSeen = lastSeen ?? saved?.lastSeen
    }

    public init?(pairing: PairingPayload) {
        guard let key = pairing.publicKey, let id = pairing.macId else { return nil }
        self.init(id: id, name: pairing.name, publicKey: key, addresses: pairing.addresses, port: pairing.port)
    }
}

extension HostAddress.Kind {
    /// Reached through Tailscale rather than the local network.
    public var isTailscale: Bool { self == .tailscale || self == .magicDNS }
}

/// Who this device is, as the Mac sees it.
public struct DeviceInfo: Sendable, Hashable {
    public var name: String
    public var platform: String
    public var appVersion: String

    public init(name: String, platform: String, appVersion: String) {
        self.name = name
        self.platform = platform
        self.appVersion = appVersion
    }
}

/// One live connection to a Mac: requests with answers, pushes, and video per stream.
public final class DisplayClient: Sendable {
    public let mac: PairedMac
    /// The address that answered.
    public let address: String
    public let macName: String
    private let channel: SecureChannel
    private let videoChannel: SecureChannel?
    var hasVideoChannel: Bool { videoChannel?.isClosed == false }
    private let nextId = Atomic<UInt32>(1)
    private let pending = Mutex<[UInt32: CheckedContinuation<HostMessage, Error>]>([:])
    private struct VideoState: Sendable {
        var handlers: [UInt32: @Sendable (VideoPacket) -> Void] = [:]
        var missed: Set<UInt32> = []
        var usingControl = false
    }
    private let videoState = Mutex(VideoState())
    private let pushes: AsyncStream<HostMessage>.Continuation
    /// Messages the Mac sends on its own (`windowsChanged`, `clipboard`, `streamEnded`, `status`…).
    public let events: AsyncStream<HostMessage>
    private let closed = Atomic<Bool>(false)

    private init(mac: PairedMac, address: String, macName: String, channel: SecureChannel, video: SecureChannel?) {
        self.mac = mac
        self.address = address
        self.macName = macName
        self.channel = channel
        self.videoChannel = video
        (events, pushes) = AsyncStream.makeStream(of: HostMessage.self, bufferingPolicy: .bufferingNewest(64))
    }

    // MARK: Connecting

    /// Pairs with the Mac in `pairing` (a QR code or Remote Code) and returns the paired Mac and the connection.
    public static func pair(
        _ pairing: PairingPayload, identity: IdentityKeyPair, device: DeviceInfo, hints: [String] = []
    ) async throws -> DisplayClient {
        guard var mac = PairedMac(pairing: pairing) else { throw PairingPayload.ParseError.invalidPayload }
        mac.addresses = hints.map { HostAddress(host: $0, kind: HostAddress.isTailscaleHost($0) ? .tailscale : .hint) } + mac.addresses
        return try await connect(to: mac, identity: identity, device: device, mode: .pair, token: pairing.token)
    }

    /// How long the local network gets before Tailscale is tried. A Tailscale connection can go through
    /// Tailscale's relays on the internet, so the local network always wins when the Mac is on it.
    static let tailscaleDelay: Duration = .milliseconds(1500)

    /// When to try each address: local ones (and Bonjour) at once, a little apart; Tailscale after `tailscaleDelay`.
    /// A chosen `route` leaves the other addresses out, and Tailscale then needn't wait.
    static func schedule(_ addresses: [HostAddress], route: ConnectionRoute = .automatic) -> [(host: String, delay: Duration)] {
        var seen = Set<String>()
        let unique = addresses.filter { seen.insert($0.host).inserted }.map { address in
            HostAddress.isTailscaleHost(address.host) ? HostAddress(host: address.host, kind: .tailscale) : address
        }
        let local = route == .tailscale ? [] : unique.filter { !$0.kind.isTailscale }
        let remote = route == .local ? [] : unique.filter { $0.kind.isTailscale }
        let remoteStart = route == .tailscale ? .zero : tailscaleDelay
        return local.enumerated().map { ($1.host, .milliseconds(120 * $0)) }
            + remote.enumerated().map { ($1.host, remoteStart + .milliseconds(120 * $0)) }
    }

    /// Connects to an already paired Mac: local addresses and Bonjour first, then Tailscale; first answer wins.
    /// `mac.route` can limit it to one of the two.
    public static func connect(
        to mac: PairedMac, identity: IdentityKeyPair, device: DeviceInfo, mode: ClientHello.Mode = .connect, token: String? = nil
    ) async throws -> DisplayClient {
        let (found, lastError) = await reach(mac)
        guard let found else {
            throw lastError ?? TransportError.failed("\(mac.name) can't be reached. Make sure Remote Display is open on the Mac and both are on the same network or Tailscale.")
        }
        let (transport, host) = (found.transport, found.host)
        let hello = ClientHello(mode: mode, pairingToken: token, deviceName: device.name, platform: device.platform, appVersion: device.appVersion)
        let (channel, server) = try await SecureHandshake.initiate(over: transport, identity: identity, macPublicKey: mac.publicKey, hello: hello)
        var named = mac
        named.name = server.macName
        // The address that worked goes first next time.
        if host != bonjour {
            named.addresses.removeAll { $0.host == host }
            named.addresses.insert(HostAddress(host: host, kind: mac.addresses.first { $0.host == host }?.kind ?? .local), at: 0)
            named.addresses.removeAll { $0.kind == .hint && $0.host != host }
        }
        var video: SecureChannel?
        if server.supportsVideoChannel == true {
            let endpoint = transport.connection.currentPath?.remoteEndpoint ?? transport.connection.endpoint
            var secondary = ClientHello(mode: .connect, deviceName: device.name, platform: device.platform, appVersion: device.appVersion)
            secondary.videoSession = channel.handshakeHash
            if let tcp = try? await TCPFrameTransport.connect(to: endpoint, timeout: 2) {
                let request = secondary
                do {
                    video = try await withTimeout(seconds: 3) {
                        try await SecureHandshake.initiate(over: tcp, identity: identity, macPublicKey: mac.publicKey, hello: request).channel
                    }
                } catch {
                    tcp.close()
                }
            }
        }
        let client = DisplayClient(mac: named, address: host, macName: server.macName, channel: channel, video: video)
        client.startReading()
        return client
    }

    /// Whether the Mac answers now. Opens a connection the way `connect` does and closes it again.
    public static func probe(_ mac: PairedMac) async -> Reach? {
        guard let found = await reach(mac).found else { return nil }
        found.transport.close()
        return Reach(path: path(to: found.host, of: mac), milliseconds: found.seconds * 1000)
    }

    static func path(to host: String, of mac: PairedMac) -> ConnectionPath {
        HostAddress.isTailscaleHost(host) || mac.addresses.contains { $0.host == host && $0.kind.isTailscale } ? .tailscale : .local
    }

    public var path: ConnectionPath? { Self.path(to: address, of: mac) }

    /// Stands for the address when Bonjour found the Mac.
    private static let bonjour = "Bonjour"

    private struct Found: Sendable {
        var transport: TCPFrameTransport
        var host: String
        /// How long the TCP handshake took: one round trip.
        var seconds: Double
    }

    /// Tries every address of `mac.route`; the first answer wins and the others are given up.
    private static func reach(_ mac: PairedMac) async -> (found: Found?, lastError: (any Error)?) {
        let port = UInt16(clamping: mac.port)
        let route = mac.route ?? .automatic
        let candidates = schedule(mac.addresses, route: route)
        // Each attempt answers a transport or its error; no state is shared between them.
        enum Attempt: Sendable {
            case connected(Found)
            case failed((any Error)?)
        }
        @Sendable func attempt(_ host: String, _ connect: @Sendable () async throws -> TCPFrameTransport) async -> Attempt {
            let start = ContinuousClock.now
            do {
                let transport = try await connect()
                return .connected(Found(transport: transport, host: host, seconds: (ContinuousClock.now - start) / .seconds(1)))
            } catch {
                return .failed(error)
            }
        }
        return await withTaskGroup(of: Attempt.self) { group in
            for (host, delay) in candidates {
                group.addTask {
                    if delay > .zero { try? await Task.sleep(for: delay) }
                    guard !Task.isCancelled else { return .failed(nil) }
                    return await attempt(host) { try await TCPFrameTransport.connect(host: host, port: port, timeout: 5) }
                }
            }
            if route != .tailscale {
                group.addTask {
                    guard let endpoint = await BonjourLookup.find(macId: mac.id, timeout: 3), !Task.isCancelled else { return .failed(nil) }
                    let result = await attempt(bonjour) { try await TCPFrameTransport.connect(to: endpoint, timeout: 5) }
                    // The addresses' own errors say more.
                    if case .failed = result { return .failed(nil) }
                    return result
                }
            }
            var found: Found?
            var lastError: (any Error)?
            for await attempt in group {
                switch attempt {
                case .failed(let error):
                    if let error { lastError = error }
                case .connected(let other):
                    if found == nil {
                        found = other
                        group.cancelAll()
                    } else {
                        other.transport.close()
                    }
                }
            }
            return (found, lastError)
        }
    }

    // MARK: Messages

    private func startReading() {
        if let videoChannel {
            Task.detached(priority: .userInitiated) { [self] in
                do {
                    while true {
                        let bytes = try await videoChannel.receive()
                        guard case .video(let packet) = try Packet.decode(bytes) else { throw TransportError.closed }
                        try videoChannel.send(DisplayJSON.encode(VideoReceipt(packet)))
                        deliver(packet, onControl: false)
                    }
                } catch {
                    // Only the media connection ended. The host resumes on the main one.
                    videoChannel.close()
                }
            }
        }
        Task.detached(priority: .userInitiated) { [self] in
            do {
                while true {
                    let plaintext = try await channel.receive()
                    switch try Packet.decode(plaintext) {
                    case .video(let packet):
                        deliver(packet, onControl: true)
                    case .control(let json):
                        let envelope = try ControlEnvelope<HostMessage>.decode(json)
                        if let re = envelope.re, let waiter = pending.withLock({ $0.removeValue(forKey: re) }) {
                            if case .error(let error) = envelope.message {
                                waiter.resume(throwing: error)
                            } else {
                                waiter.resume(returning: envelope.message)
                            }
                        } else if envelope.re != nil, case .streamStarted(let late) = envelope.message {
                            // An open request timed out or was cancelled before its reply.
                            send(.closeStream(streamId: late.streamId))
                        } else {
                            pushes.yield(envelope.message)
                        }
                    }
                }
            } catch {
                finish(error)
            }
        }
    }

    private func finish(_ error: Error) {
        guard !closed.exchange(true, ordering: .relaxed) else { return }
        channel.close()
        videoChannel?.close()
        videoState.withLock { $0 = VideoState() }
        let waiters = pending.withLock { pending in
            defer { pending.removeAll() }
            return Array(pending.values)
        }
        waiters.forEach { $0.resume(throwing: TransportError.closed) }
        pushes.finish()
    }

    public var isClosed: Bool { closed.load(ordering: .relaxed) }

    /// Sends without waiting for an answer (input, clipboard).
    public func send(_ message: ClientMessage) {
        guard let data = try? ControlEnvelope(message).encoded() else { return }
        do {
            try channel.send(Packet.control(data).encoded())
        } catch {
            finish(error)
        }
    }

    /// Sends and waits for the answer. An `error` answer throws `DisplayError`.
    public func request(_ message: ClientMessage, timeout: Double = 15) async throws -> HostMessage {
        let id = nextId.add(1, ordering: .relaxed).oldValue
        let data = try ControlEnvelope(message, id: id).encoded()
        do {
            return try await waitForAnswer(id: id, data: data, timeout: timeout)
        } catch {
            pending.withLock { $0.removeValue(forKey: id) }?.resume(throwing: error)
            throw error
        }
    }

    private func waitForAnswer(id: UInt32, data: Data, timeout: Double) async throws -> HostMessage {
        try await withTimeout(seconds: timeout) { [self] in
            try await withCheckedThrowingContinuation { continuation in
                let installed = pending.withLock { requests in
                    guard !isClosed, !Task.isCancelled else { return false }
                    requests[id] = continuation
                    return true
                }
                guard installed else {
                    continuation.resume(throwing: TransportError.closed)
                    return
                }
                do {
                    try channel.send(Packet.control(data).encoded())
                } catch {
                    pending.withLock { $0.removeValue(forKey: id) }?.resume(throwing: error)
                }
            }
        }
    }

    private func deliver(_ packet: VideoPacket, onControl: Bool) {
        let handler = videoState.withLock { state -> (@Sendable (VideoPacket) -> Void)? in
            if onControl { state.usingControl = true }
            guard onControl || !state.usingControl else { return nil }
            // Video on the independent connection can beat streamStarted.
            let handler = state.handlers[packet.streamId]
            if handler == nil {
                if state.missed.count >= 32 { state.missed.removeAll() }
                state.missed.insert(packet.streamId)
            }
            return handler
        }
        handler?(packet)
    }

    /// Video for `streamId` goes to `handler`, on the reading thread.
    public func onVideo(_ streamId: UInt32, _ handler: (@Sendable (VideoPacket) -> Void)?) {
        let missed = videoState.withLock { state in
            state.handlers[streamId] = handler
            return state.missed.remove(streamId) != nil
        }
        if missed, handler != nil { send(.requestKeyframe(streamId: streamId)) }
    }

    public func close() {
        finish(TransportError.closed)
    }
}

/// Finds a Mac by its ID in the Bonjour TXT record.
enum BonjourLookup {
    static func find(macId: String, timeout: Double) async -> NWEndpoint? {
        let once = ResumeOnce<NWEndpoint?>()
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: DisplayProtocol.bonjourType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { results, _ in
            for result in results {
                if case .bonjour(let txt) = result.metadata, txt["id"] == macId {
                    once.resume(with: .success(result.endpoint))
                }
            }
        }
        browser.stateUpdateHandler = { state in
            if case .failed = state { once.resume(with: .success(nil)) }
        }
        browser.start(queue: DispatchQueue(label: "remotedisplay.bonjour"))
        Task {
            try? await Task.sleep(for: .seconds(timeout))
            once.resume(with: .success(nil))
        }
        let endpoint = try? await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { once.install($0) }
        } onCancel: {
            once.resume(with: .success(nil))
        }
        browser.cancel()
        return endpoint ?? nil
    }
}
