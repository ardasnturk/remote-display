import AppKit
import CoreImage.CIFilterBuiltins
import ServiceManagement
import SwiftUI
import RemoteDisplayHost
import RemoteDisplayClient
import RemoteDisplayKit

@main
struct RemoteDisplayApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuPanel().environment(model)
        } label: {
            MenuBarLabel().environment(model)
        }
        .menuBarExtraStyle(.window)

        Window("Pair iPhone or iPad", id: "pair") {
            PairingWindow().environment(model)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)

        Window("Connect to a Mac", id: "viewer") {
            ViewerWindow()
                .environment(model)
                .environment(model.viewer)
                .onOpenURL { model.open($0) }
        }
        .handlesExternalEvents(matching: [PairingPayload.host])
        .defaultLaunchBehavior(.suppressed)

        WindowGroup("Remote Display", id: "stream", for: StreamTarget.self) { $target in
            if let target {
                StreamWindow(target: target)
                    .environment(model.viewer)
                    .onAppear { model.dock.opened() }
                    .onDisappear { model.dock.closed() }
            }
        }
        .handlesExternalEvents(matching: [])
        .defaultSize(width: 1100, height: 720)
        // A stream belongs to one connection: windows of the other Mac aren't brought back at launch.
        .restorationBehavior(.disabled)

        Window("Welcome to Remote Display", id: "welcome") {
            OnboardingWindow().environment(model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }
}

@MainActor @Observable
final class AppModel {
    let host: DisplayHost?
    let startError: String?
    let updater = AppUpdater()
    /// This Mac using another Mac.
    let viewer: DisplayModel
    /// Which of the other Macs can be reached.
    let presence: MacPresence
    let dock = DockPresence { policy in
        NSApp.setActivationPolicy(policy)
        if policy == .regular { NSApp.activate() }
    }
    /// A pairing link opened from outside, waiting for the viewer's pair sheet.
    var pendingLink: String?
    /// `--allow-own-mac` lets this Mac pair with itself, to test the viewer on one Mac.
    let allowsOwnMac = ProcessInfo.processInfo.arguments.contains("--allow-own-mac")
    private var hub: Hub?
    private var replacementWatch: ReplacementWatch?
    var launchesAtLogin = SMAppService.mainApp.status == .enabled

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        viewer = DisplayModel(store: .macViewer, device: DisplayModel.defaultDevice(appVersion: version))
        presence = MacPresence(store: .macViewer)
        do {
            let host = try DisplayHost(version: version)
            self.host = host
            startError = nil
        } catch {
            host = nil
            startError = error.localizedDescription
        }
    }

    func launch() {
        guard let host, hub == nil else { return }
        host.start()
        let hub = Hub(host: host)
        try? hub.start()
        self.hub = hub
        updater.startAutomaticChecks()
        // A copy replaced on disk while it runs loses screen capture: open the new one instead.
        replacementWatch = ReplacementWatch { [weak self] in self?.relaunch() }
        if !host.screenRecording || !host.accessibility {
            NSApp.activate()
        }
    }

    /// A `remotedisplay://pair` link opened on this Mac.
    func open(_ url: URL) {
        guard url.scheme == PairingPayload.scheme else { return }
        pendingLink = url.absoluteString
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {}
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func quit() {
        hub?.stop()
        NSApp.terminate(nil)
    }

    /// Quits and opens again, which macOS needs before Screen Recording takes effect.
    func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Opens the app only once this copy has gone, so `open` doesn't just bring it forward.
        task.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                          Bundle.main.bundlePath, String(ProcessInfo.processInfo.processIdentifier)]
        try? task.run()
        quit()
    }
}

struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: (model.host?.connected.isEmpty ?? true) ? "macwindow.on.rectangle" : "macwindow.badge.plus")
            .task {
                model.launch()
                // A menu bar app opens no window by itself: the guide is opened here on first launch.
                if Onboarding.shouldPresent {
                    openWindow(id: "welcome")
                    NSApp.activate()
                }
            }
    }
}

struct MenuPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Remote Display").font(.headline)
                    Text(statusLine).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let host = model.host {
                if !host.screenRecording || !host.accessibility {
                    PermissionsBox(host: host)
                } else if host.captureRefused {
                    CaptureRefusedBox { model.relaunch() }
                }
                Button {
                    openWindow(id: "pair")
                    NSApp.activate()
                } label: {
                    Label("Pair iPhone or iPad…", systemImage: "qrcode")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                DevicesList(host: host)
                Button {
                    openWindow(id: "viewer")
                    NSApp.activate()
                } label: {
                    Label("Connect to a Mac…", systemImage: "desktopcomputer")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                Button {
                    openWindow(id: "welcome")
                    NSApp.activate()
                } label: {
                    Label("Setup Guide…", systemImage: "sparkles")
                }
                .buttonStyle(.link)
                .font(.callout)
            } else if let error = model.startError {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            Divider()
            Toggle("Open at Login", isOn: Binding(get: { model.launchesAtLogin }, set: { model.setLaunchAtLogin($0) }))
            if let host = model.host { KeepAwakeToggle(host: host) }
            UpdateRow(updater: model.updater)
            HStack {
                Link("Website", destination: URL(string: "https://remote-display.ardasnturk.com")!)
                Spacer()
                Button("Quit") { model.quit() }
            }
            .font(.callout)
        }
        .padding(16)
        .frame(width: 320)
    }

    private var statusLine: String {
        guard let host = model.host else { return String(localized: "Not running") }
        if let port = host.port {
            let count = host.connected.count
            switch count {
            case 0: return String(localized: "Ready on port \(String(port))")
            case 1: return String(localized: "1 device connected")
            default: return String(localized: "\(count.formatted()) devices connected")
            }
        }
        return host.listenerError == nil
            ? String(localized: "Starting…")
            : String(localized: "Remote Display can't open a network port. Quit other copies of it and try again.")
    }
}

struct KeepAwakeToggle: View {
    @Bindable var host: DisplayHost

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Keep This Mac Awake", isOn: $host.keepsAwake)
            Text("While it's plugged in, so your devices can always reach it.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Screen Recording is on, but macOS refuses this running copy, as after an update in place.
struct CaptureRefusedBox: View {
    let restart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("macOS isn't letting Remote Display see the screen", systemImage: "exclamationmark.triangle")
                .font(.subheadline.bold())
            Text("This happens when Remote Display was updated or replaced while it was running. A restart fixes it.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Restart Remote Display", action: restart).controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Notices when the app's own executable is replaced on disk, by Homebrew, a copied DMG or a
/// build, and asks for a relaunch once the new file has stopped changing.
@MainActor
final class ReplacementWatch {
    private struct Stamp: Equatable {
        var file: Int
        var modified: Date
        var size: Int
    }

    private let path: String
    private let original: Stamp?
    private var pending: Stamp?
    private var timer: Timer?

    init(onReplaced: @escaping @MainActor () -> Void) {
        path = Bundle.main.executablePath ?? ""
        original = Self.stamp(path)
        guard original != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let now = Self.stamp(self.path), now != self.original else { return }
                // Wait for one quiet interval so a copy in progress is never launched half-written.
                if now == self.pending {
                    self.timer?.invalidate()
                    onReplaced()
                } else {
                    self.pending = now
                }
            }
        }
    }

    private static func stamp(_ path: String) -> Stamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let file = attributes[.systemFileNumber] as? Int,
              let modified = attributes[.modificationDate] as? Date,
              let size = attributes[.size] as? Int else { return nil }
        return Stamp(file: file, modified: modified, size: size)
    }
}

struct PermissionsBox: View {
    let host: DisplayHost

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Remote Display needs two permissions").font(.subheadline.bold())
            row("Screen Recording", detail: "To show your windows", granted: host.screenRecording) { host.requestScreenRecording() }
            row("Accessibility", detail: "To click and type", granted: host.accessibility) { Onboarding.askForAccessibility(host) }
            AccessibilityHint(host: host, compact: true)
            if !host.screenRecording {
                Text("After turning Screen Recording on, quit and reopen Remote Display.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func row(_ title: LocalizedStringKey, detail: LocalizedStringKey, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle").foregroundStyle(granted ? .green : .secondary)
            VStack(alignment: .leading) {
                Text(title).font(.callout)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("Allow…", action: action).controlSize(.small) }
        }
    }
}

struct DevicesList: View {
    let host: DisplayHost

    var body: some View {
        if !host.devices.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Paired devices").font(.caption.bold()).foregroundStyle(.secondary)
                ForEach(host.devices) { device in
                    HStack {
                        Image(systemName: device.platform == "macOS" ? "laptopcomputer" : device.platform == "iPadOS" ? "ipad" : "iphone")
                        Text(device.name).lineLimit(1)
                        if host.connected[device.id] != nil {
                            Circle().fill(.green).frame(width: 7, height: 7)
                        }
                        Spacer()
                        Button {
                            host.remove(device)
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                    .font(.callout)
                }
            }
        }
    }
}

struct UpdateRow: View {
    let updater: AppUpdater

    var body: some View {
        HStack {
            switch updater.state {
            case .available(let release):
                Text("Version \(release.version.description) is available").font(.callout)
                Spacer()
                Button("Install") { Task { await updater.installUpdate() } }.controlSize(.small)
            case .downloading(let progress):
                ProgressView(value: progress).controlSize(.small)
            case .installing:
                Text("Installing…").font(.callout)
            case .failed(let message):
                Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
            default:
                Text("Version \(updater.currentVersion)").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Check for Updates") { Task { await updater.checkForUpdates(userInitiated: true) } }
                    .controlSize(.small)
                    .disabled(updater.isBusy)
            }
        }
    }
}

/// The QR code for pairing: a new one-time code every five minutes.
struct PairingWindow: View {
    var body: some View {
        VStack(spacing: 18) {
            Text("Pair iPhone or iPad").font(.title2.bold())
            Text("Open Remote Display on your iPhone or iPad and scan this code. Inside Remote Code it pairs by itself.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            PairingCode(side: 260, showsCopyLink: true)
            Text("To use this Mac from another Mac, copy the link and paste it in Connect to a Mac on the other Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your iPhone or iPad needs to be on the same network as this Mac, or on the same Tailscale network.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
    }
}

enum QRCode {
    static func image(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
