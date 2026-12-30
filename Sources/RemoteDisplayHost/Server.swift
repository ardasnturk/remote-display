#if os(macOS)
import AppKit
import Network
import Observation
import RemoteDisplayKit

/// A device allowed to connect.
public struct PairedDevice: Sendable, Hashable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var platform: String
    public var publicKey: Data
    public var pairedAt: Date
    public var lastSeen: Date?
}

/// Remote Display on the Mac: the listener, pairing, the paired devices and the connected ones.
@MainActor @Observable
public final class DisplayHost {
    nonisolated public static let supportFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/RemoteDisplay")

    public let version: String
    public private(set) var port: UInt16?
    public private(set) var devices: [PairedDevice] = []
    public private(set) var connected: [String: String] = [:]
    public private(set) var listenerError: String?
    public private(set) var screenRecording = Permissions.screenRecording
    public private(set) var accessibility = Permissions.accessibility
    /// macOS refuses screen capture although Screen Recording is on; a restart fixes it.
    public private(set) var captureRefused = false

    let identity: IdentityKeyPair
    private var listener: NWListener?
    private var tokens: [String: Date] = [:]
    private var sessions: [ObjectIdentifier: ClientSession] = [:]
    private let devicesFile = DisplayHost.supportFolder.appendingPathComponent("devices.json")
    private var clipboard: ClipboardWatcher?
    private var permissionTimer: Timer?
    private var health = MacHealth.current()
    private var healthDate = Date()
    private var locked = ScreenLock.system.isLocked()
    private let awake = KeepAwake()
    private static let keepsAwakeKey = "remoteDisplay.keepsAwake"

    /// Doesn't let the Mac fall asleep while it's plugged in, so devices can always reach it.
    /// While a device is connected it stays awake either way.
    public var keepsAwake = UserDefaults.standard.bool(forKey: DisplayHost.keepsAwakeKey) {
        didSet {
            UserDefaults.standard.set(keepsAwake, forKey: Self.keepsAwakeKey)
            updateAwake()
        }
    }

    public init(version: String, identityStore: any IdentityStore = KeychainIdentityStore(service: "com.ardasenturk.RemoteDisplay")) throws {
        self.version = version
        identity = try identityStore.loadOrCreateIdentity()
        if let data = try? Data(contentsOf: devicesFile), let stored = try? DisplayJSON.decode([PairedDevice].self, from: data) {
            devices = stored
        }
    }

    public var macName: String { Host.current().localizedName ?? "Mac" }
    public var macId: String { identity.fingerprint }

    // MARK: Listening

    public func start() {
        guard listener == nil else { return }
        startListener(DisplayProtocol.ports.lowerBound)
        clipboard = ClipboardWatcher { [weak self] text in
            Task { @MainActor in self?.sessions.values.forEach { $0.push(.clipboard(text)) } }
        }
        NotificationCenter.default.addObserver(forName: CaptureHealth.changed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.captureRefused = CaptureHealth.isRefused }
        }
        // The timer below notices too; these are sooner.
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshPermissions() }
            }
        }
        updateAwake()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshPermissions() }
        }
    }

    private func updateAwake() {
        awake.apply(Wakefulness(always: keepsAwake, onPower: KeepAwake.onPower, connected: !sessions.isEmpty,
                                streaming: sessions.values.contains(where: \.isStreaming)))
    }

    /// Looks at everything devices are told about, and tells them when it changed.
    public func refreshPermissions() {
        updateAwake()
        let locked = ScreenLock.system.isLocked()
        let screen = Permissions.screenRecording
        let access = Permissions.accessibility
        // Battery and disk change slowly: once a minute is enough.
        let before = health
        if Date().timeIntervalSince(healthDate) > 60 {
            healthDate = Date()
            health = .current()
        }
        guard screen != screenRecording || access != accessibility || health != before || locked != self.locked else { return }
        screenRecording = screen
        accessibility = access
        self.locked = locked
        let status = status
        sessions.values.forEach { $0.push(.status(status)) }
    }

    var status: HostStatus {
        HostStatus(macName: macName, version: version, screenRecording: screenRecording, accessibility: accessibility, model: HardwareModel.name,
                   health: health, actions: SystemAction.allCases.map(\.rawValue), locked: locked, reportsLoad: true)
    }

    private func startListener(_ port: UInt16) {
        guard DisplayProtocol.ports.contains(port), let nwPort = NWEndpoint.Port(rawValue: port) else {
            listenerError = "No free port between \(DisplayProtocol.ports.lowerBound) and \(DisplayProtocol.ports.upperBound)."
            return
        }
        do {
            let parameters = TCPFrameTransport.parameters()
            parameters.allowLocalEndpointReuse = true
            let listener = try NWListener(using: parameters, on: nwPort)
            let txt = NWTXTRecord(["id": macId, "v": "\(DisplayProtocol.version)"])
            listener.service = NWListener.Service(name: macName, type: DisplayProtocol.bonjourType, txtRecord: txt)
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.port = port
                        self.listenerError = nil
                    case .failed:
                        listener.cancel()
                        self.listener = nil
                        self.startListener(port + 1)
                    default: break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { await self?.accept(connection) }
            }
            listener.start(queue: DispatchQueue(label: "remotedisplay.listener"))
            self.listener = listener
        } catch {
            startListener(port + 1)
        }
    }

    private func accept(_ connection: NWConnection) async {
        // Also observe terminal states when the request loop is busy handling input.
        let (termination, signal) = AsyncStream<Void>.makeStream()
        do {
            try await TCPFrameTransport.ready(connection, timeout: 10) { signal.finish() }
        } catch {
            return
        }
        let transport = TCPFrameTransport(connection: connection)
        let identity = self.identity
        let name = macName
        do {
            let peer = try await SecureHandshake.respond(over: transport, identity: identity, macName: name, supportsVideoChannel: true) { key, hello in
                await self.authorize(key, hello)
            }
            if let binding = peer.hello.videoSession {
                guard let owner = sessions.values.first(where: { $0.matches(key: peer.publicKey, binding: binding) }),
                      owner.attachVideo(peer.channel) else { peer.channel.close(); return }
                return
            }
            let session = ClientSession(peer: peer, host: self)
            sessions[ObjectIdentifier(session)] = session
            updateAwake()
            connected[peer.deviceId] = peer.hello.deviceName
            if let index = devices.firstIndex(where: { $0.id == peer.deviceId }) {
                devices[index].lastSeen = Date()
                devices[index].name = peer.hello.deviceName
                saveDevices()
            }
            session.start()
            Task { [weak session] in
                for await _ in termination {}
                session?.close()
            }
        } catch {
            // Refused or broken handshakes end here.
        }
    }

    private func authorize(_ key: Data, _ hello: ClientHello) -> HandshakeDecision {
        let id = KeyFingerprint.identifier(for: key)
        if let binding = hello.videoSession {
            guard hello.mode == .connect, sessions.values.contains(where: { $0.matches(key: key, binding: binding) }) else {
                return .reject(DisplayError(.unauthorized, "No matching session."))
            }
        }
        switch hello.mode {
        case .connect:
            guard devices.contains(where: { $0.id == id && $0.publicKey == key }) else {
                return .reject(DisplayError(.deviceRevoked, "This device is no longer paired with \(macName). Pair it again."))
            }
            return .accept
        case .pair:
            tokens = tokens.filter { $0.value > Date() }
            guard let token = hello.pairingToken, tokens.removeValue(forKey: token) != nil else {
                return .reject(DisplayError(.pairingTokenInvalid, "This pairing code has expired or was already used. Show a new one on the Mac."))
            }
            devices.removeAll { $0.id == id }
            devices.append(PairedDevice(id: id, name: hello.deviceName, platform: hello.platform, publicKey: key, pairedAt: Date(), lastSeen: Date()))
            saveDevices()
            return .accept
        }
    }

    func ended(_ session: ClientSession) {
        sessions[ObjectIdentifier(session)] = nil
        updateAwake()
        if !sessions.values.contains(where: { $0.deviceId == session.deviceId }) {
            connected[session.deviceId] = nil
        }
    }

    // MARK: Pairing

    /// A one-time pairing payload, valid for five minutes.
    public func makePairing() -> PairingPayload {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token = Base64URL.encode(Data(bytes))
        let expiry = Date().addingTimeInterval(PairingPayload.tokenLifetime)
        tokens[token] = expiry
        let addresses = NetworkAddresses.current()
        return PairingPayload(
            name: macName, publicKey: identity.publicKey, localAddresses: addresses.local, tailscaleAddresses: addresses.tailscale,
            magicDNSName: nil, port: Int(port ?? DisplayProtocol.defaultPort), token: token, expiresAt: expiry
        )
    }

    public func remove(_ device: PairedDevice) {
        devices.removeAll { $0.id == device.id }
        saveDevices()
        sessions.values.filter { $0.deviceId == device.id }.forEach { $0.close() }
    }

    private func saveDevices() {
        try? FileManager.default.createDirectory(at: Self.supportFolder, withIntermediateDirectories: true)
        if let data = try? DisplayJSON.encode(devices) {
            FileManager.default.createFile(atPath: devicesFile.path, contents: data, attributes: [.posixPermissions: 0o600])
        }
    }

    // MARK: Permissions

    public func requestScreenRecording() {
        Permissions.requestScreenRecording()
        if !Permissions.screenRecording { Permissions.openSettings("Privacy_ScreenCapture") }
    }

    public func requestAccessibility() {
        Permissions.requestAccessibility()
    }

    func setClipboard(_ text: String) {
        clipboard?.set(text)
    }
}

/// Sends the Mac's clipboard text when it changes, and takes text from the devices.
final class ClipboardWatcher: @unchecked Sendable {
    private var changeCount = NSPasteboard.general.changeCount
    private var timer: Timer?

    init(onChange: @escaping @Sendable (String) -> Void) {
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            guard let self else { return }
            let pasteboard = NSPasteboard.general
            guard pasteboard.changeCount != self.changeCount else { return }
            self.changeCount = pasteboard.changeCount
            if let text = pasteboard.string(forType: .string), text.utf8.count < 1_000_000 { onChange(text) }
        }
    }

    func set(_ text: String) {
        DispatchQueue.main.async { [self] in
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            changeCount = pasteboard.changeCount
        }
    }
}

enum NetworkAddresses {
    /// IPv4 addresses of the Mac: local ones and Tailscale's (100.64.0.0/10).
    static func current() -> (local: [String], tailscale: [String]) {
        var local: [String] = []
        var tailscale: [String] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return ([], []) }
        defer { freeifaddrs(pointer) }
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(item.pointee.ifa_flags)
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let parts = ip.split(separator: ".").compactMap { Int($0) }
            if parts.count == 4, parts[0] == 100, (64...127).contains(parts[1]) {
                tailscale.append(ip)
            } else if !ip.hasPrefix("169.254.") {
                local.append(ip)
            }
        }
        return (local, tailscale)
    }
}
#endif
