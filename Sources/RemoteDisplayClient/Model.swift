import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#endif
import RemoteDisplayKit

func L(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module)
}

/// Settings the person chooses on the device.
public struct DisplayPreferences: Codable, Hashable, Sendable {
    public var quality: PictureQuality = .automatic
    public var fps: Int = 60
    /// Resize Mac windows to fit this screen or iPad window.
    public var fitWindows = true
    /// Window switching with ⌘1…⌘9 and ⌃Tab.
    public var switchingShortcuts = true

    public init() {}

    static let key = "remoteDisplay.preferences"

    public static func load() -> DisplayPreferences {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(DisplayPreferences.self, from: $0) } ?? DisplayPreferences()
    }

    public func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// The paired Macs and this device's key. Remote Code keeps its own list under another key.
public struct PairingStore: Sendable {
    public let defaultsKey: String
    public let keychainService: String

    public init(defaultsKey: String = "remoteDisplay.macs", keychainService: String = "com.ardasenturk.RemoteDisplay.device") {
        self.defaultsKey = defaultsKey
        self.keychainService = keychainService
    }

    public func identity() throws -> IdentityKeyPair {
        try KeychainIdentityStore(service: keychainService).loadOrCreateIdentity()
    }

    public func macs() -> [PairedMac] {
        UserDefaults.standard.data(forKey: defaultsKey).flatMap { try? DisplayJSON.decode([PairedMac].self, from: $0) } ?? []
    }

    public func save(_ mac: PairedMac) {
        var list = macs().filter { $0.id != mac.id }
        list.insert(mac, at: 0)
        UserDefaults.standard.set(try? DisplayJSON.encode(list), forKey: defaultsKey)
    }

    public func mac(_ id: String) -> PairedMac? {
        macs().first { $0.id == id }
    }

    /// Changes a saved Mac without moving it to the front of the list.
    public func update(_ mac: PairedMac) {
        UserDefaults.standard.set(try? DisplayJSON.encode(macs().map { $0.id == mac.id ? mac : $0 }), forKey: defaultsKey)
    }

    public func remove(_ id: String) {
        UserDefaults.standard.set(try? DisplayJSON.encode(macs().filter { $0.id != id }), forKey: defaultsKey)
    }
}

/// The pretend Mac's ID, known on every platform; it is never saved.
enum DemoMac {
    static let id = "demo"
}

/// Everything the screens show about one Mac, and the actions on it.
@MainActor @Observable
public final class DisplayModel {
    public enum State: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    public private(set) var state: State = .idle
    public private(set) var mac: PairedMac?
    public private(set) var status: HostStatus?
    public private(set) var windows: [MacWindow] = []
    public private(set) var displays: [MacDisplay] = []
    public private(set) var apps: [MacApp] = []
    public private(set) var thumbnails: [UInt32: PlatformImage] = [:]
    public private(set) var icons: [String: PlatformImage] = [:]
    public var preferences = DisplayPreferences.load() {
        didSet { preferences.save() }
    }
    /// Held for the next key or click, like mPad's edit bar.
    public var stickyModifiers: Modifiers = []
    public var lastError: String?
    /// macOS refuses to show the Mac's windows although Screen Recording is on there, which a
    /// restart of Remote Display on the Mac fixes. The overview says so instead of looking empty.
    public var captureRefused: Bool {
        switch windowsRefusal {
        case .captureRefused: true
        // A Mac before 0.1.6 reports the refusal as Screen Recording being off while its status,
        // which may arrive later, says it's on.
        case .screenRecordingRequired: status?.screenRecording == true
        default: false
        }
    }
    /// Why the Mac last refused the window list; nil once it sends one.
    private var windowsRefusal: DisplayError.Code?
    /// Why the last connection attempt failed, when the Mac said so.
    public private(set) var failureCode: DisplayError.Code?

    public let store: PairingStore
    public let device: DeviceInfo
    @ObservationIgnored private(set) var client: (any DisplayConnection)?
    /// Counts connection attempts, so an answer to an earlier one can't replace a later choice.
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var lastRecovery: ContinuousClock.Instant?
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var iconRequests = Set<String>()
    @ObservationIgnored private var thumbnailRequests = Set<UInt32>()
    @ObservationIgnored let streams = StreamRegistry()

    public init(store: PairingStore = PairingStore(), device: DeviceInfo) {
        self.store = store
        self.device = device
    }

    public static func defaultDevice(appVersion: String) -> DeviceInfo {
        #if canImport(UIKit)
        DeviceInfo(name: UIDevice.current.name, platform: UIDevice.current.userInterfaceIdiom == .pad ? "iPadOS" : "iOS", appVersion: appVersion)
        #else
        DeviceInfo(name: Host.current().localizedName ?? "Mac", platform: "macOS", appVersion: appVersion)
        #endif
    }

    public var isConnected: Bool { state == .connected && client?.isClosed == false }

    /// The pretend Mac inside the app, for trying Remote Display without one.
    public var isDemo: Bool {
        #if os(iOS)
        mac?.id == DemoConnection.macId
        #else
        false
        #endif
    }

    // MARK: Connecting

    public func pair(_ pairing: PairingPayload, hints: [String] = []) async {
        await run {
            let client = try await DisplayClient.pair(pairing, identity: try self.store.identity(), device: self.device, hints: hints)
            // Saved at once: the code works only once, even if another Mac is chosen meanwhile.
            var mac = client.mac
            mac.keepNotes(of: self.store.mac(mac.id))
            self.store.save(mac)
            return client
        }
    }

    #if os(iOS)
    /// Connects to the demo Mac: sample windows, a desktop and apps, drawn on this device.
    /// It is never saved with the paired Macs.
    public func startDemo() async {
        await run { DemoConnection(version: self.device.appVersion) }
    }

    /// Back to the start, as if no Mac were connected.
    public func leaveDemo() {
        guard isDemo else { return }
        disconnect()
        mac = nil
        state = .idle
    }
    #endif

    public func connect(_ mac: PairedMac) async {
        #if os(iOS)
        if mac.id == DemoConnection.macId { return await startDemo() }
        #endif
        if self.mac?.id == mac.id, isConnected || state == .connecting { return }
        if self.mac?.id != mac.id { clearLists() }
        self.mac = mac
        await run {
            try await DisplayClient.connect(to: mac, identity: try self.store.identity(), device: self.device)
        }
    }

    /// Chooses the way to `mac` and remembers it. The Mac being used is connected again that way.
    public func setRoute(_ route: ConnectionRoute, for mac: PairedMac) async {
        guard mac.id != DemoMac.id, var saved = store.mac(mac.id), (saved.route ?? .automatic) != route else { return }
        saved.route = route
        store.update(saved)
        guard self.mac?.id == mac.id else { return }
        disconnect()
        await connect(saved)
    }

    /// Reconnects to the last Mac, for example when the app returns to the foreground.
    public func reconnect() async {
        guard let mac, !isConnected, state != .connecting else { return }
        await connect(mac)
    }

    func run(_ connect: @escaping @MainActor () async throws -> any DisplayConnection) async {
        disconnect()
        state = .connecting
        failureCode = nil
        let attempt = attempt
        do {
            let client = try await connect()
            guard attempt == self.attempt else { return client.close() }
            self.client = client
            var connected = client.mac
            if connected.id != DemoMac.id {
                // The Mac doesn't know what this device keeps about it.
                connected.keepNotes(of: store.mac(connected.id))
                connected.lastSeen = Date()
                store.save(connected)
            }
            if mac?.id != connected.id { clearLists() }
            mac = connected
            state = .connected
            listen(client)
            await refresh()
        } catch {
            guard attempt == self.attempt else { return }
            switch error {
            case let error as DisplayError: failureCode = error.code
            case .rejected(let error) as HandshakeError: failureCode = error.code
            default: break
            }
            state = .failed(Self.message(error))
        }
    }

    public func disconnect() {
        attempt += 1
        listening?.cancel()
        client?.close()
        client = nil
        streams.removeAll()
        windowsRefusal = nil
        if state == .connected || state == .connecting { state = .idle }
    }

    public func forget(_ mac: PairedMac) {
        store.remove(mac.id)
        #if os(iOS)
        MacPasswords(store: store).delete(mac.id)
        #endif
        if self.mac?.id == mac.id {
            disconnect()
            self.mac = nil
            state = .idle
        }
    }

    static func message(_ error: Error) -> String {
        switch error {
        case let error as DisplayError: message(error)
        case .rejected(let error) as HandshakeError: message(error)
        case .clockSkew as HandshakeError: L("The clocks of the Mac and this device differ. Turn on automatic date and time on both.")
        case .timedOut as HandshakeError, is TimeoutError: L("The Mac didn't answer in time.")
        case let error as HandshakeError: error.description
        case .closed as TransportError: L("The connection to the Mac was lost.")
        case .failed as TransportError: L("Can't reach the Mac. Check that it's awake, Remote Display is running, and both are on the same network or on Tailscale.")
        case let error as TransportError: error.description
        default: error.localizedDescription
        }
    }

    /// The Mac sends English messages; the device shows its own words for the codes it knows.
    static func message(_ error: DisplayError) -> String {
        switch error.code {
        case .unauthorized: L("The Mac refused the connection. Pair this device again.")
        case .deviceRevoked: L("This device is no longer paired with the Mac. Pair it again.")
        case .pairingTokenInvalid: L("This pairing code has expired or was already used. Show a new one on the Mac.")
        case .protocolMismatch: L("The Mac and this device run different versions of Remote Display. Update both.")
        case .clockSkew: L("The clocks of the Mac and this device differ. Turn on automatic date and time on both.")
        case .screenRecordingRequired: L("Turn on Screen Recording for Remote Display on the Mac: System Settings → Privacy & Security → Screen & System Audio Recording.")
        case .accessibilityRequired: L("Turn on Accessibility for Remote Display on the Mac: System Settings → Privacy & Security → Accessibility.")
        case .notFound: L("It's no longer on the Mac.")
        case .captureFailed: L("The Mac couldn't show this window.")
        case .captureRefused: L("The Mac isn't letting Remote Display see its screen. Quit Remote Display on the Mac and open it again.")
        case .unlockFailed: L("The Mac is still locked. Check the password and try again.")
        default: error.message
        }
    }

    private func listen(_ client: any DisplayConnection) {
        listening = Task { [weak self] in
            for await message in client.events {
                guard let self else { return }
                switch message {
                case .status(let status):
                    self.status = status
                    self.remember(status)
                case .windowsChanged: await self.refreshWindows()
                case .clipboard(let text): SystemClipboard.string = text
                case .streamEnded(let ended): self.streams.ended(ended)
                case .streamUpdated(let info): self.streams.updated(info)
                case .error(let error): self.lastError = error.message
                default: break
                }
            }
            guard let self, self.client === client else { return }
            self.client = nil
            let interrupted = self.streams.live
            self.streams.removeAll()
            self.state = .failed(L("The connection to the Mac was lost."))
            if client is DisplayClient, !interrupted.isEmpty {
                self.recover(interrupted, from: client.mac.id)
            }
        }
    }

    /// One retry for an unexpected drop while viewing. Explicit disconnects,
    /// route changes and choosing a different Mac supersede this attempt.
    private func recover(_ interrupted: [StreamController], from macID: String) {
        let token = attempt
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, attempt == token, mac?.id == macID,
                  interrupted.contains(where: { $0.canResume }) else { return }
            #if os(iOS)
            guard UIApplication.shared.applicationState != .background else { return }
            #endif
            if let lastRecovery, ContinuousClock.now - lastRecovery < .seconds(10) { return }
            lastRecovery = .now
            await reconnect()
            for stream in interrupted {
                guard mac?.id == macID, isConnected, attempt == token + 1 else { return }
                if stream.canResume { await stream.open() }
            }
        }
    }

    /// Nothing of the Mac used before may show under another Mac's name.
    private func clearLists() {
        status = nil
        windows = []
        displays = []
        apps = []
        thumbnails = [:]
        lastError = nil
    }

    /// The shelf shows this about the Mac later, without a connection.
    private func remember(_ status: HostStatus) {
        guard var mac else { return }
        mac.model = status.model ?? mac.model
        if let health = status.health {
            mac.health = health
            mac.healthDate = Date()
        }
        self.mac = mac
        guard var saved = store.mac(mac.id) else { return }
        saved.model = mac.model
        saved.health = mac.health
        saved.healthDate = mac.healthDate
        saved.lastSeen = Date()
        store.update(saved)
    }

    // MARK: The Mac as a whole

    /// The way the connection goes right now.
    public var path: ConnectionPath? { isConnected ? client?.path : nil }

    /// How long a message to the Mac and its answer take, in milliseconds.
    func roundTrip() async -> Double? {
        guard let client else { return nil }
        let start = ContinuousClock.now
        guard (try? await client.request(.ping(0), timeout: 3)) != nil else { return nil }
        return (ContinuousClock.now - start) / .milliseconds(1)
    }

    /// Whether the connected Mac says how busy it is.
    public var reportsLoad: Bool { isConnected && status?.reportsLoad == true }

    /// How busy the Mac is right now; nil when it doesn't say.
    func load() async -> MacLoad? {
        // An older Mac app drops the connection on messages it doesn't know.
        guard reportsLoad, let client, case .load(let load) = try? await client.request(.load, timeout: 5) else { return nil }
        return load
    }

    /// What the connected Mac can be told to do.
    public var actions: [SystemAction] {
        isConnected ? (status?.actions ?? []).compactMap(SystemAction.init) : []
    }

    /// Locks the Mac or puts it to sleep. Asleep it can't answer, so the connection ends first.
    public func perform(_ action: SystemAction) async -> Bool {
        guard actions.contains(action) else { return false }
        do {
            _ = try await request(.system(action))
            if action == .sleep { disconnect() }
            return true
        } catch {
            lastError = Self.message(error)
            return false
        }
    }

    /// The Mac is at its lock screen and can be unlocked from here.
    public var isLocked: Bool { isConnected && status?.locked == true }

    /// Has the Mac type its password at the lock screen, and waits until it's open.
    func unlock(password: String) async throws {
        // An older Mac app drops the connection on messages it doesn't know.
        guard let client, status?.locked != nil else { throw TransportError.closed }
        _ = try await client.request(.unlock(password: password), timeout: 20)
    }

    // MARK: Lists

    public func refresh() async {
        await refreshWindows()
        guard let client else { return }
        do {
            let answer = try await client.request(.listApps)
            if case .apps(let apps) = answer { self.apps = apps }
        } catch {
            lastError = Self.message(error)
        }
    }

    public func refreshWindows() async {
        guard let client else { return }
        do {
            if case .windows(let list) = try await client.request(.listWindows) {
                windows = list.windows
                displays = list.displays
                thumbnails = thumbnails.filter { id, _ in list.windows.contains { $0.id == id } }
                windowsRefusal = nil
            }
        } catch let error as DisplayError where error.code == .screenRecordingRequired || error.code == .captureRefused {
            windows = []
            displays = []
            windowsRefusal = error.code
        } catch {
            lastError = Self.message(error)
        }
    }

    public func loadThumbnail(_ window: MacWindow, force: Bool = false) {
        guard let client, force || thumbnails[window.id] == nil, thumbnailRequests.insert(window.id).inserted else { return }
        Task {
            defer { thumbnailRequests.remove(window.id) }
            if case .thumbnail(let thumbnail) = try? await client.request(.thumbnail(windowId: window.id, maxPixels: 480)),
               let image = PlatformImage(data: thumbnail.jpeg) {
                thumbnails[window.id] = image
            }
        }
    }

    public func icon(_ bundleId: String?) -> PlatformImage? {
        guard let bundleId else { return nil }
        if let icon = icons[bundleId] { return icon }
        if let client, iconRequests.insert(bundleId).inserted {
            Task {
                if case .appIcon(let icon) = try? await client.request(.appIcon(bundleId: bundleId)), let image = PlatformImage(data: icon.png) {
                    icons[bundleId] = image
                }
            }
        }
        return nil
    }

    public func launch(_ app: MacApp) async {
        do {
            _ = try await client?.request(.launchApp(bundleId: app.bundleId))
            try? await Task.sleep(for: .milliseconds(800))
            await refreshWindows()
        } catch {
            lastError = Self.message(error)
        }
    }

    /// The window `offset` places after `window` in the list, for ⌃Tab.
    public func window(after window: MacWindow?, offset: Int) -> MacWindow? {
        guard !windows.isEmpty else { return nil }
        let index = window.flatMap { current in windows.firstIndex { $0.id == current.id } } ?? 0
        return windows[(index + offset + windows.count) % windows.count]
    }

    // MARK: Input

    public func send(_ message: ClientMessage) {
        client?.send(message)
    }

    /// Applies and clears the sticky modifiers.
    func takeModifiers(_ modifiers: Modifiers = []) -> Modifiers {
        defer { stickyModifiers = [] }
        return modifiers.union(stickyModifiers)
    }

    public func press(_ keyCode: UInt16, _ modifiers: Modifiers = []) {
        let all = takeModifiers(modifiers)
        client?.send(.key(KeyInput(keyCode: keyCode, down: true, modifiers: all)))
        client?.send(.key(KeyInput(keyCode: keyCode, down: false, modifiers: all)))
    }

    /// Moves between the Mac's desktops and full-screen apps with Mission Control's own shortcuts
    /// (⌃← and ⌃→), or shows them all (⌃↑). Held modifiers are left for the next key.
    ///
    /// The arrows go with Fn, as a Mac keyboard sends them: macOS ignores those shortcuts
    /// without it. Sending it from here makes them work with older Remote Display versions too.
    public func moveSpace(_ move: SpaceMove) {
        let key = switch move {
        case .previous: MacKey.left
        case .next: MacKey.right
        case .overview: MacKey.up
        }
        let modifiers: Modifiers = [.control, .function]
        client?.send(.key(KeyInput(keyCode: key, down: true, modifiers: modifiers)))
        client?.send(.key(KeyInput(keyCode: key, down: false, modifiers: modifiers)))
    }

    /// Paste: this device's clipboard goes to the Mac first.
    public func paste() {
        if let text = SystemClipboard.string { client?.send(.clipboard(text)) }
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            press(MacKey.v, .command)
        }
    }

    func request(_ message: ClientMessage) async throws -> HostMessage {
        guard let client else { throw TransportError.closed }
        return try await client.request(message)
    }

    func onVideo(_ streamId: UInt32, _ handler: (@Sendable (VideoPacket) -> Void)?) {
        client?.onVideo(streamId, handler)
    }
}

/// Open streams by ID, so pushes reach the screen showing them.
@MainActor final class StreamRegistry {
    private var controllers: [UInt32: WeakStream] = [:]

    private struct WeakStream {
        weak var value: StreamController?
    }

    func add(_ controller: StreamController, id: UInt32) {
        controllers[id] = WeakStream(value: controller)
    }

    func remove(_ id: UInt32) {
        controllers[id] = nil
    }

    var live: [StreamController] { controllers.values.compactMap(\.value) }

    func removeAll() {
        controllers.values.forEach { $0.value?.connectionLost() }
        controllers.removeAll()
    }

    func ended(_ ended: StreamEnded) {
        controllers[ended.streamId]?.value?.ended(ended)
        controllers[ended.streamId] = nil
    }

    func updated(_ info: StreamInfo) {
        controllers[info.streamId]?.value?.updated(info)
    }
}

/// A move between the Mac's Spaces: its desktops and full-screen apps.
public enum SpaceMove: Sendable {
    case previous, next
    /// Mission Control: every Space and window at once.
    case overview
}
