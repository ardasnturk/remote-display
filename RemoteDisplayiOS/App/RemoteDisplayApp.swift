import AVFoundation
import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

@main
struct RemoteDisplayApp: App {
    @State private var model = DisplayModel(device: DisplayModel.defaultDevice(
        appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    ))

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
        // On iPad, every Mac window can have an iPad window of its own.
        WindowGroup(for: StreamTarget.self) { $target in
            if let target {
                StreamWindow(model: model, target: target)
            }
        }
    }
}

struct RootView: View {
    @Bindable var model: DisplayModel
    @State private var macs: [PairedMac] = []
    @State private var scanning = false
    @State private var showsSettings = false
    @State private var pairingError: String?
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    var body: some View {
        Group {
            if model.mac == nil, macs.isEmpty {
                PhoneOnboarding(scan: { scanning = true }, demo: startDemo, error: pairingError, busy: model.state == .connecting)
            } else if model.mac == nil {
                WelcomeView(macs: macs, scan: { scanning = true }, demo: startDemo, choose: { mac in Task { await model.connect(mac) } },
                            error: pairingError, busy: model.state == .connecting)
            } else {
                DisplayRootView(
                    model: model,
                    openInNewWindow: supportsMultipleWindows ? { openWindow(value: $0) } : nil,
                    accessory: AnyView(macMenu)
                )
            }
        }
        .sheet(isPresented: $scanning) {
            ScannerSheet { code in
                scanning = false
                handle(code)
            }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(model: model, macs: $macs)
        }
        .onOpenURL { handle($0.absoluteString) }
        .onAppear {
            macs = model.store.macs()
            if model.mac == nil, let last = macs.first { Task { await model.connect(last) } }
        }
        .onChange(of: model.state) { _, state in
            macs = model.store.macs()
            if case .failed(let message) = state, model.mac == nil { pairingError = message }
        }
    }

    private var macMenu: some View {
        Menu {
            ForEach(macs) { mac in
                Button {
                    Task { await model.connect(mac) }
                } label: {
                    Label(mac.name, systemImage: mac.id == model.mac?.id ? "checkmark" : "desktopcomputer")
                }
            }
            if model.isDemo {
                Button(String(localized: "Leave the Demo"), systemImage: "xmark.circle") { model.leaveDemo() }
            }
            Divider()
            Button(model.isDemo ? String(localized: "Pair a Mac…") : String(localized: "Pair Another Mac…"), systemImage: "qrcode.viewfinder") { scanning = true }
            Button(String(localized: "Settings"), systemImage: "gearshape") { showsSettings = true }
        } label: {
            Image(systemName: "desktopcomputer")
        }
    }

    private func startDemo() {
        pairingError = nil
        Task { await model.startDemo() }
    }

    private func handle(_ code: String) {
        if code == "remotedisplay://demo" { return startDemo() }
        do {
            let pairing = try PairingPayload.parse(code)
            pairingError = nil
            Task { await model.pair(pairing) }
        } catch {
            pairingError = String(localized: "That isn't a Remote Display pairing code. Open the Remote Display menu on your Mac and choose Pair iPhone or iPad.")
        }
    }
}

struct WelcomeView: View {
    let macs: [PairedMac]
    let scan: () -> Void
    let demo: () -> Void
    let choose: (PairedMac) -> Void
    let error: String?
    var busy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Image("Glyph")
                    .resizable()
                    .frame(width: 96, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .padding(.top, 40)
                Text("Your Mac's windows, here").font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text("Install Remote Display on your Mac from remote-display.ardasnturk.com, open its menu and choose Pair iPhone or iPad. Then scan the code.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button(action: scan) {
                    Label("Scan Pairing Code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(busy)
                Button("Try It Without a Mac", action: demo)
                    .font(.subheadline.weight(.medium))
                    .disabled(busy)
                if busy {
                    ProgressView(String(localized: "Connecting to your Mac…"))
                } else if let error {
                    Text(error).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center)
                }
                if !macs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Paired Macs").font(.headline)
                        ForEach(macs) { mac in
                            Button { choose(mac) } label: {
                                Label(mac.name, systemImage: "desktopcomputer").frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                Text("Remote Display works on your local network or through Tailscale. Nothing goes through a server.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }
}

/// A Mac window in its own iPad window.
struct StreamWindow: View {
    @Bindable var model: DisplayModel
    let target: StreamTarget

    var body: some View {
        NavigationStack {
            if model.isConnected {
                StreamScreen(model: model, target: target)
            } else {
                ProgressView(String(localized: "Connecting…"))
                    .task { await model.reconnect() }
            }
        }
    }
}

struct SettingsView: View {
    @Bindable var model: DisplayModel
    @Binding var macs: [PairedMac]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Picture") {
                    Picker("Picture Quality", selection: $model.preferences.quality) {
                        Text("Automatic").tag(PictureQuality.automatic)
                        Text("High").tag(PictureQuality.high)
                        Text("Balanced").tag(PictureQuality.balanced)
                        Text("Data Saver").tag(PictureQuality.saver)
                    }
                    Picker("Frame Rate", selection: $model.preferences.fps) {
                        Text("60 fps").tag(60)
                        Text("30 fps").tag(30)
                    }
                }
                Section {
                    Toggle("Fit Mac Windows to This Screen", isOn: $model.preferences.fitWindows)
                    Toggle("⌘1…⌘9 and ⌃Tab Switch Windows", isOn: $model.preferences.switchingShortcuts)
                } footer: {
                    Text("Fitting resizes the window on the Mac to the size of this screen or iPad window.")
                }
                Section("Paired Macs") {
                    ForEach(macs) { mac in
                        Text(mac.name)
                    }
                    .onDelete { offsets in
                        for index in offsets { model.forget(macs[index]) }
                        macs = model.store.macs()
                    }
                }
                Section {
                    Link("Website", destination: URL(string: "https://remote-display.ardasnturk.com")!)
                    Link("Source Code", destination: URL(string: "https://github.com/ardasnturk/remote-display")!)
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

/// Reads a QR code with the camera; a link can be pasted instead.
struct ScannerSheet: View {
    let found: (String) -> Void
    @State private var denied = false

    var body: some View {
        NavigationStack {
            ZStack {
                if denied {
                    ContentUnavailableView("Camera Access Needed", systemImage: "camera",
                                           description: Text("Allow the camera in Settings to scan the pairing code."))
                } else {
                    QRScanner(found: found).ignoresSafeArea()
                }
            }
            .navigationTitle("Scan Pairing Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button("Paste Link", systemImage: "doc.on.clipboard") {
                        if let text = UIPasteboard.general.string { found(text) }
                    }
                }
            }
        }
        .task {
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                denied = !(await AVCaptureDevice.requestAccess(for: .video))
            } else {
                denied = AVCaptureDevice.authorizationStatus(for: .video) != .authorized
            }
        }
    }
}

struct QRScanner: UIViewControllerRepresentable {
    let found: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.found = found
        return controller
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {}
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var found: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    /// Turns the picture with the device, so it moves the way the camera moves in any orientation.
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        self.preview = preview
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        preview.connection?.videoRotationAngle = rotation.videoRotationAngleForHorizonLevelPreview
        rotationObservation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, change in
            guard let angle = change.newValue else { return }
            Task { @MainActor in self?.preview?.connection?.videoRotationAngle = angle }
        }
        self.rotation = rotation
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        let value = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue
        MainActor.assumeIsolated {
            guard !done, let value, value.hasPrefix("remotedisplay://") else { return }
            done = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            found?(value)
        }
    }
}
