import AppKit
import CoreImage.CIFilterBuiltins
import ServiceManagement
import SwiftUI
import RemoteDisplayHost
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
    }
}

@MainActor @Observable
final class AppModel {
    let host: DisplayHost?
    let startError: String?
    let updater = AppUpdater()
    private var hub: Hub?
    var launchesAtLogin = SMAppService.mainApp.status == .enabled

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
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
        if !host.screenRecording || !host.accessibility {
            NSApp.activate()
        }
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
}

struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Image(systemName: (model.host?.connected.isEmpty ?? true) ? "macwindow.on.rectangle" : "macwindow.badge.plus")
            .task { model.launch() }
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
            } else if let error = model.startError {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            Divider()
            Toggle("Open at Login", isOn: Binding(get: { model.launchesAtLogin }, set: { model.setLaunchAtLogin($0) }))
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

struct PermissionsBox: View {
    let host: DisplayHost

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Remote Display needs two permissions").font(.subheadline.bold())
            row("Screen Recording", detail: "To show your windows", granted: host.screenRecording) { host.requestScreenRecording() }
            row("Accessibility", detail: "To click and type", granted: host.accessibility) { host.requestAccessibility() }
            Text("After turning Screen Recording on, quit and reopen Remote Display.")
                .font(.caption).foregroundStyle(.secondary)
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
                        Image(systemName: device.platform == "iPadOS" ? "ipad" : "iphone")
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
/// The image is made once per code; only the countdown below it ticks.
struct PairingWindow: View {
    @Environment(AppModel.self) private var model
    @State private var pairing: PairingPayload?
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 18) {
            Text("Pair iPhone or iPad").font(.title2.bold())
            Text("Open Remote Display on your iPhone or iPad and scan this code. Inside Remote Code it pairs by itself.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            if let pairing, let image {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 260, height: 260)
                    .padding(14)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
                PairingCountdown(expiresAt: pairing.expiresAt, onExpire: refresh)
            } else {
                ProgressView().frame(width: 288, height: 288)
            }
            Text("Your iPhone or iPad needs to be on the same network as this Mac, or on the same Tailscale network.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .onAppear(perform: refresh)
    }

    private func refresh() {
        let next = model.host?.makePairing()
        pairing = next
        image = next?.url.flatMap { QRCode.image($0.absoluteString) }
    }
}

/// "Valid for 4:59", redrawn every second on its own.
private struct PairingCountdown: View {
    let expiresAt: Date
    let onExpire: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(expiresAt.timeIntervalSince(context.date)))
            let time = String(format: "%d:%02d", left / 60, left % 60)
            Text("Valid for \(time)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .onChange(of: left == 0) { _, expired in
                    if expired { onExpire() }
                }
        }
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
