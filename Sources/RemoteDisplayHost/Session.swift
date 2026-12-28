#if os(macOS)
import AppKit
import RemoteDisplayKit
import Synchronization

/// One connected iPhone or iPad.
final class ClientSession: @unchecked Sendable {
    let deviceId: String
    let deviceName: String
    private let channel: SecureChannel
    private weak var host: DisplayHost?
    private let streams = Mutex<[UInt32: WindowStream]>([:])
    private let nextStream = Atomic<UInt32>(1)
    private var scrollRemainder = (0.0, 0.0)
    private var windowWatcher: Task<Void, Never>?

    @MainActor init(peer: AuthenticatedPeer, host: DisplayHost) {
        deviceId = peer.deviceId
        deviceName = peer.hello.deviceName
        channel = peer.channel
        self.host = host
    }

    var isStreaming: Bool { streams.withLock { !$0.isEmpty } }

    @MainActor func start() {
        push(.status(host?.status ?? HostStatus(macName: "Mac", version: "", screenRecording: false, accessibility: false)))
        Task.detached(priority: .userInitiated) { [self] in
            do {
                while true {
                    let plaintext = try await channel.receive()
                    guard case .control(let json) = try Packet.decode(plaintext) else { continue }
                    let envelope = try ControlEnvelope<ClientMessage>.decode(json)
                    await handle(envelope)
                }
            } catch {
                await end()
            }
        }
        windowWatcher = Task { [weak self] in
            var last: [UInt32: Rect] = [:]
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, Permissions.screenRecording else { continue }
                let current = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
                    .filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
                    .reduce(into: [UInt32: Rect]()) { map, info in
                        guard let id = info[kCGWindowNumber as String] as? UInt32, let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                              let rect = CGRect(dictionaryRepresentation: bounds) else { return }
                        map[id] = Rect(rect)
                    }
                if Set(current.keys) != Set(last.keys), !last.isEmpty { self.push(.windowsChanged) }
                last = current
            }
        }
    }

    func push(_ message: HostMessage) {
        reply(message, re: nil)
    }

    private func reply(_ message: HostMessage, re: UInt32?) {
        guard let data = try? ControlEnvelope(message, re: re).encoded() else { return }
        try? channel.send(Packet.control(data).encoded())
    }

    private func sendVideo(_ packet: VideoPacket) {
        try? channel.send(Packet.video(packet).encoded())
    }

    func close() {
        channel.close()
    }

    @MainActor private func end() {
        windowWatcher?.cancel()
        let open = streams.withLock { streams in
            defer { streams.removeAll() }
            return Array(streams.values)
        }
        open.forEach { $0.stop() }
        channel.close()
        host?.ended(self)
    }

    // MARK: Messages

    private func handle(_ envelope: ControlEnvelope<ClientMessage>) async {
        do {
            if let answer = try await answer(envelope.message) {
                if envelope.id != nil { reply(answer, re: envelope.id) }
            } else if envelope.id != nil {
                reply(.ok, re: envelope.id)
            }
        } catch let error as DisplayError {
            if envelope.id != nil { reply(.error(error), re: envelope.id) } else { push(.error(error)) }
        } catch {
            let wrapped = DisplayError(.internal, error.localizedDescription)
            if envelope.id != nil { reply(.error(wrapped), re: envelope.id) } else { push(.error(wrapped)) }
        }
    }

    private func requireAccessibility() throws {
        guard Permissions.accessibility else {
            throw DisplayError(.accessibilityRequired, "Turn on Accessibility for Remote Display on the Mac: System Settings → Privacy & Security → Accessibility.")
        }
    }

    private func stream(_ id: UInt32) -> WindowStream? {
        streams.withLock { $0[id] }
    }

    private func answer(_ message: ClientMessage) async throws -> HostMessage? {
        switch message {
        case .listWindows:
            return .windows(try await Catalog.windows())
        case .listApps:
            return .apps(Catalog.apps())
        case .thumbnail(let windowId, let maxPixels):
            return .thumbnail(Thumbnail(windowId: windowId, jpeg: try await Catalog.thumbnail(windowId: windowId, maxPixels: min(maxPixels, 800))))
        case .appIcon(let bundleId):
            guard let png = await MainActor.run(body: { Catalog.icon(bundleId: bundleId) }) else { throw DisplayError(.notFound, "No icon.") }
            return .appIcon(AppIcon(bundleId: bundleId, png: png))
        case .openStream(let request):
            let id = nextStream.add(1, ordering: .relaxed).oldValue
            let stream = WindowStream(
                id: id, request: request,
                send: { [weak self] in self?.sendVideo($0) },
                backlog: { [weak self] in self?.channel.queuedBytes ?? 0 },
                changed: { [weak self] in self?.push(.streamUpdated($0)) },
                ended: { [weak self] ended in
                    self?.streams.withLock { $0[ended.streamId] = nil }
                    self?.push(.streamEnded(ended))
                }
            )
            let info = try await stream.start()
            streams.withLock { $0[id] = stream }
            return .streamStarted(info)
        case .updateStream(let update):
            stream(update.streamId)?.update(update)
            return nil
        case .closeStream(let id):
            let stream = streams.withLock { $0.removeValue(forKey: id) }
            stream?.stop()
            return nil
        case .requestKeyframe(let id):
            stream(id)?.requestKeyframe()
            return nil
        case .focus(let windowId):
            try requireAccessibility()
            let list = try await Catalog.windows()
            guard let window = list.windows.first(where: { $0.id == windowId }) else { throw DisplayError(.notFound, "The window is gone.") }
            await MainActor.run { WindowControl.raise(window) }
            return nil
        case .launchApp(let bundleId):
            try await Catalog.launch(bundleId: bundleId)
            return nil
        case .pointer(let input):
            try requireAccessibility()
            guard let stream = stream(input.streamId) else { return nil }
            if input.action == .down, let window = stream.macWindow, NSWorkspace.shared.frontmostApplication?.processIdentifier != window.pid {
                await MainActor.run { WindowControl.raise(window) }
            }
            InputInjector.pointer(input, at: stream.point(x: input.x, y: input.y))
            return nil
        case .scroll(let input):
            try requireAccessibility()
            guard let stream = stream(input.streamId) else { return nil }
            scrollRemainder.0 += input.dy
            scrollRemainder.1 += input.dx
            let lines = (Int32(scrollRemainder.0.rounded(.towardZero)), Int32(scrollRemainder.1.rounded(.towardZero)))
            scrollRemainder.0 -= Double(lines.0)
            scrollRemainder.1 -= Double(lines.1)
            InputInjector.scroll(input, at: stream.point(x: input.x, y: input.y), lines: lines)
            return nil
        case .key(let input):
            try requireAccessibility()
            InputInjector.key(input)
            return nil
        case .text(let text):
            try requireAccessibility()
            InputInjector.type(text)
            return nil
        case .clipboard(let text):
            await host?.setClipboard(text)
            return nil
        case .system(let action):
            // Lock is a key press; sleep needs nothing.
            if action == .lock { try requireAccessibility() }
            await action.perform()
            return nil
        case .unlock(let password):
            try requireAccessibility()
            try await ScreenLock.system.unlock(password: password)
            await host?.refreshPermissions()
            return nil
        case .load:
            return .load(try await LoadMeter.shared.read())
        case .ping(let time):
            return .pong(time)
        }
    }
}
#endif
