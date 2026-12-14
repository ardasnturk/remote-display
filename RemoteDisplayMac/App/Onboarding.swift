import AppKit
import SwiftUI
import RemoteDisplayHost
import RemoteDisplayKit

/// The first-launch guide: what Remote Display does and how, the two permissions, and pairing a device.
/// It comes back on its own until it is finished, and the menu can open it again. The page is kept in
/// UserDefaults, so when macOS quits and reopens the app after a permission is turned on, the guide
/// opens again where it was.
enum Onboarding {
    static let doneKey = "remoteDisplay.onboarding.done"
    static let pageKey = "remoteDisplay.onboarding.page"
    static let accessibilityAskedKey = "remoteDisplay.accessibility.askedAt"
    static let testFlight = URL(string: "https://testflight.apple.com/join/F4h9AK37")!

    /// Shown at launch until finished, unless this Mac was already set up before the guide existed.
    static var shouldPresent: Bool {
        if ProcessInfo.processInfo.arguments.contains("--show-onboarding") { return true }
        if UserDefaults.standard.bool(forKey: doneKey) { return false }
        let devices = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/RemoteDisplay/devices.json")
        let paired = ((try? Data(contentsOf: devices))?.count ?? 0) > 4
        if paired, CGPreflightScreenCaptureAccess(), AXIsProcessTrusted() {
            UserDefaults.standard.set(true, forKey: doneKey)
            return false
        }
        return true
    }

    /// Asks macOS for Accessibility and remembers when, so a grant that never arrives can be explained.
    @MainActor static func askForAccessibility(_ host: DisplayHost) {
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: accessibilityAskedKey)
        host.requestAccessibility()
    }
}

/// macOS keeps the Accessibility switch for a signature, so after a reinstall or a copy signed
/// another way the switch can be on in System Settings while Remote Display still isn't trusted.
/// Shown a few seconds after asking, and again after a relaunch, until it is granted.
struct AccessibilityHint: View {
    let host: DisplayHost
    var compact = false
    @AppStorage(Onboarding.accessibilityAskedKey) private var askedAt: Double = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { context in
            if isStuck(at: context.date) {
                if compact { compactHint } else { fullHint }
            }
        }
    }

    private func isStuck(at date: Date) -> Bool {
        if host.accessibility { return false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--accessibility-hint") { return true }
        #endif
        return askedAt > 0 && date.timeIntervalSince1970 - askedAt > 6
    }

    private var message: Text {
        Text("Already on in System Settings? macOS may still be keeping it for an older copy of Remote Display. Select Remote Display there, remove it with −, then turn it on again.")
    }

    private var fullHint: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 8) {
                message
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Accessibility Settings") { Permissions.openSettings("Privacy_Accessibility") }
                    .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .transition(.opacity)
    }

    private var compactHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            message
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Accessibility Settings") { Permissions.openSettings("Privacy_Accessibility") }
                .buttonStyle(.link)
                .font(.caption)
        }
    }
}

struct OnboardingWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Onboarding.pageKey) private var page = 0
    @AppStorage(Onboarding.doneKey) private var done = false
    @State private var forward = true

    private let pageCount = 5

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                content
                    .id(page)
                    .transition(.asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                    ))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            footer
        }
        .frame(width: 700, height: 580)
        .background(OnboardingBackground())
    }

    @ViewBuilder private var content: some View {
        switch page {
        case 0: WelcomePage()
        case 1: HowItWorksPage()
        case 2: PermissionsPage()
        case 3: ConnectPage()
        default: DonePage()
        }
    }

    private var footer: some View {
        HStack {
            if page > 0 {
                Button("Back") { go(page - 1) }
                    .controlSize(.large)
            } else {
                // A Mac that only uses another Mac needs no permissions and no pairing code.
                Button("Only Connect to Another Mac") { connectOnly() }
                    .buttonStyle(.link)
            }
            Spacer()
            Button {
                if page < pageCount - 1 {
                    go(page + 1)
                } else {
                    finish()
                }
            } label: {
                Group {
                    if page == pageCount - 1 {
                        Text("Start Using Remote Display")
                    } else {
                        Text("Continue")
                    }
                }
                .frame(minWidth: 90)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .overlay {
            HStack(spacing: 7) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: index == page ? 18 : 7, height: 7)
                }
            }
            .animation(.snappy, value: page)
        }
        .background(.bar)
    }

    private func go(_ next: Int) {
        forward = next > page
        withAnimation(.smooth(duration: 0.35)) { page = min(max(next, 0), pageCount - 1) }
    }

    private func connectOnly() {
        finish()
        openWindow(id: "viewer")
        NSApp.activate()
    }

    private func finish() {
        done = true
        page = 0
        dismissWindow(id: "welcome")
    }
}

// MARK: Pages

private struct WelcomePage: View {
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .blue.opacity(0.35), radius: 24, y: 10)
                .scaleEffect(appeared ? 1 : 0.85)
                .opacity(appeared ? 1 : 0)
            VStack(spacing: 8) {
                Text("Your Mac, on your iPhone and iPad")
                    .font(.system(size: 30, weight: .bold))
                    .multilineTextAlignment(.center)
                Text("Remote Display puts your Mac's windows, or its whole screen, on your iPhone and iPad, and lets you use them as if you were sitting at the Mac.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) {
                FeatureRow(systemImage: "macwindow.on.rectangle", title: "One window, or the whole screen",
                           detail: "A window fills your device and is resized to fit it. Full screen and pinch to zoom work too.")
                FeatureRow(systemImage: "hand.tap", title: "Touch, trackpad and keyboard",
                           detail: "Tap to click, scroll, drag and type. Connect a keyboard and it works like the Mac's own.")
                FeatureRow(systemImage: "lock.shield", title: "Private by design",
                           detail: "Your devices connect straight to this Mac, end-to-end encrypted. No account and no server.")
            }
            .frame(maxWidth: 500)
            .padding(.top, 6)
        }
        .padding(36)
        .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.35)) { appeared = true } }
    }
}

private struct HowItWorksPage: View {
    var body: some View {
        VStack(spacing: 26) {
            PageTitle(title: "How it works", detail: "Three steps, all between this Mac and your device.")
            HStack(spacing: 0) {
                DiagramNode(systemImage: "laptopcomputer", title: "This Mac")
                DiagramLink()
                DiagramNode(systemImage: "ipad.and.iphone", title: "iPhone or iPad")
            }
            .frame(maxWidth: 480)
            VStack(alignment: .leading, spacing: 16) {
                StepRow(number: 1, title: "You pick a window or a screen",
                        detail: "Remote Display captures only what you choose, with the screen capture built into macOS.")
                StepRow(number: 2, title: "The Mac sends it straight to your device",
                        detail: "The picture is compressed in hardware and encrypted end to end. It travels over your local network, or over Tailscale when you are away.")
                StepRow(number: 3, title: "Your touches come back as clicks",
                        detail: "Taps, scrolls and keys reach the Mac as real clicks and keystrokes. A window you fit to your device gets its size back when you leave.")
            }
            .frame(maxWidth: 520)
        }
        .padding(36)
    }
}

private struct PermissionsPage: View {
    @Environment(AppModel.self) private var model
    @State private var askedForScreenRecording = false

    var body: some View {
        VStack(spacing: 18) {
            PageTitle(title: "Two permissions", detail: "macOS asks you to allow these once. Remote Display uses them only while a device is showing your Mac.")
            if let host = model.host {
                VStack(spacing: 12) {
                    PermissionCard(
                        systemImage: "rectangle.dashed.badge.record", title: "Screen Recording",
                        detail: "So your device can see the windows and screens you pick.",
                        granted: host.screenRecording
                    ) {
                        askedForScreenRecording = true
                        host.requestScreenRecording()
                    }
                    PermissionCard(
                        systemImage: "accessibility", title: "Accessibility",
                        detail: "So your taps and keys can click and type on the Mac, and windows can be resized to fit.",
                        granted: host.accessibility
                    ) {
                        Onboarding.askForAccessibility(host)
                    }
                }
                .frame(maxWidth: 540)
                AccessibilityHint(host: host)
                    .frame(maxWidth: 540)
                if !host.screenRecording {
                    VStack(spacing: 8) {
                        Text("macOS turns Screen Recording on after Remote Display restarts. Once you've switched it on in System Settings, restart here.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Restart Remote Display") { model.relaunch() }
                            .buttonStyle(.bordered)
                            .tint(askedForScreenRecording ? .accentColor : .secondary)
                    }
                    .frame(maxWidth: 480)
                } else if host.accessibility {
                    Label("All set. You can continue.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.callout.weight(.medium))
                }
            }
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 20)
    }
}

private struct ConnectPage: View {
    @Environment(AppModel.self) private var model
    @State private var startCount: Int?

    var body: some View {
        VStack(spacing: 16) {
            PageTitle(title: "Connect your iPhone or iPad", detail: "Pair once; after that your device finds this Mac by itself.")
            if let host = model.host {
                if let device = newDevice(host) {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(.green)
                            .symbolEffect(.bounce, value: device.id)
                        Text("\(device.name) is paired").font(.title2.bold())
                        Text("Open Remote Display on it whenever you want to use this Mac.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 40)
                    .transition(.scale.combined(with: .opacity))
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 10) {
                            NumberBadge(number: 1)
                            Text("Get the app").font(.headline)
                            QRImage(text: Onboarding.testFlight.absoluteString, side: 108)
                            Text("Scan with the Camera on your iPhone or iPad to install it from TestFlight.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(width: 170)
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary).padding(.top, 80)
                        VStack(spacing: 10) {
                            NumberBadge(number: 2)
                            Text("Scan this code in the app").font(.headline)
                            PairingCode(side: 166)
                        }
                        .frame(width: 240)
                    }
                    RemoteCodeNote()
                        .frame(maxWidth: 520)
                }
            }
        }
        .padding(30)
        .animation(.spring(duration: 0.5), value: model.host?.devices.count)
        .onAppear { startCount = model.host?.devices.count }
    }

    private func newDevice(_ host: DisplayHost) -> PairedDevice? {
        guard let startCount, host.devices.count > startCount else { return nil }
        return host.devices.last
    }
}

private struct DonePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 76))
                .foregroundStyle(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom))
                .symbolEffect(.bounce, options: .nonRepeating)
            PageTitle(title: "You're all set", detail: "Remote Display waits in the menu bar. Click its icon to pair another device, check the permissions, or quit.")
            Text("Look for \(Image(systemName: "macwindow.on.rectangle")) at the top of your screen.")
            .font(.callout)
            .foregroundStyle(.secondary)
            Toggle("Open Remote Display at login", isOn: Binding(get: { model.launchesAtLogin }, set: { model.setLaunchAtLogin($0) }))
                .toggleStyle(.switch)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(36)
    }
}

// MARK: Pieces

/// A one-time pairing QR code with its countdown; a new code comes when it runs out.
struct PairingCode: View {
    @Environment(AppModel.self) private var model
    var side: CGFloat = 260
    /// Shows a button that copies the link inside the code, for pairing another Mac.
    var showsCopyLink = false
    @State private var pairing: PairingPayload?
    @State private var copied = false
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 10) {
            if let pairing, let image {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: side, height: side)
                    .padding(side / 18)
                    .background(.white, in: RoundedRectangle(cornerRadius: side / 16))
                PairingCountdown(expiresAt: pairing.expiresAt, onExpire: refresh)
                if showsCopyLink, let url = pairing.url {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                        copied = true
                    } label: {
                        if copied {
                            Label("Copied", systemImage: "checkmark")
                        } else {
                            Label("Copy Link", systemImage: "link")
                        }
                    }
                    .help("Copies the pairing link, for pairing another Mac")
                }
            } else {
                ProgressView().frame(width: side + side / 9, height: side + side / 9)
            }
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        let next = model.host?.makePairing()
        pairing = next
        copied = false
        image = next?.url.flatMap { QRCode.image($0.absoluteString) }
    }
}

/// "Valid for 4:59", redrawn every second on its own.
struct PairingCountdown: View {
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

private struct QRImage: View {
    let text: String
    let side: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).interpolation(.none).resizable()
            } else {
                Color.clear
            }
        }
        .frame(width: side, height: side)
        .padding(side / 14)
        .background(.white, in: RoundedRectangle(cornerRadius: 12))
        .onAppear { image = QRCode.image(text) }
    }
}

private struct RemoteCodeNote: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "puzzlepiece.extension.fill")
                .font(.title2)
                .foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 3) {
                Text("Using Remote Code?").font(.callout.weight(.semibold))
                Text("Add Remote Display from Remote Code's Settings → Extensions. Its Display tab pairs by itself, so you can skip this step.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.indigo.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct PageTitle: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 28, weight: .bold))
            Text(detail)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct FeatureRow: View {
    let systemImage: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom))
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct StepRow: View {
    let number: Int
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            NumberBadge(number: number)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct NumberBadge: View {
    let number: Int

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.callout.bold())
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom), in: Circle())
    }
}

private struct DiagramNode: View {
    let systemImage: String
    let title: LocalizedStringKey

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .light))
                .frame(width: 92, height: 76)
                .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.separator))
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
    }
}

/// The dashed line between the Mac and the device, with a lock and dots moving along it.
private struct DiagramLink: View {
    var body: some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 38))
                        path.addLine(to: CGPoint(x: width, y: 38))
                    }
                    .stroke(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
                    ForEach(0..<3, id: \.self) { index in
                        let x = (phase + Double(index) / 3).truncatingRemainder(dividingBy: 1) * width
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 7, height: 7)
                            .position(x: x, y: 38)
                    }
                    Image(systemName: "lock.fill")
                        .font(.callout)
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.linearGradient(colors: [.blue, .indigo], startPoint: .top, endPoint: .bottom), in: Circle())
                        .position(x: width / 2, y: 38)
                }
            }
        }
        .frame(height: 96)
    }
}

private struct PermissionCard: View {
    let systemImage: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let granted: Bool
    let allow: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(granted ? .green : .accentColor)
                .frame(width: 40, height: 40)
                .background((granted ? Color.green : Color.accentColor).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.green)
                    .font(.callout.weight(.medium))
                    .transition(.scale.combined(with: .opacity))
            } else {
                Button("Allow…", action: allow)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(granted ? Color.green.opacity(0.4) : Color.secondary.opacity(0.15)))
        .animation(.spring(duration: 0.4), value: granted)
    }
}

private struct OnboardingBackground: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(colors: [Color.blue.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 460)
            RadialGradient(colors: [Color.indigo.opacity(0.14), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}
