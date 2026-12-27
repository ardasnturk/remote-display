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
    @State private var saved: [PairedMac] = []
    @State private var presence: MacPresence
    @State private var path: [ShelfDestination] = []
    @State private var selected: PairedMac?
    @State private var scanning = false
    @State private var showsSettings = false
    @State private var pairing = false
    @State private var pairingError: String?
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    init(model: DisplayModel) {
        self.model = model
        _presence = State(initialValue: MacPresence(store: model.store))
    }

    /// In the order they were paired: the saved list puts the Mac used last first, and cards shouldn't jump.
    private var macs: [PairedMac] {
        let demo = model.isDemo ? model.mac.map { [$0] } ?? [] : []
        return saved.sorted { $0.pairedAt < $1.pairedAt } + demo
    }

    var body: some View {
        Group {
            if macs.isEmpty {
                PhoneOnboarding(scan: { scanning = true }, demo: startDemo, error: pairingError, busy: pairing)
            } else {
                ShelfView(
                    model: model, macs: macs, presence: presence, path: $path, selected: $selected, pairing: pairing,
                    openInNewWindow: supportsMultipleWindows ? { openWindow(value: $0) } : nil,
                    add: { scanning = true }, settings: { showsSettings = true }, setRoute: setRoute, forget: forget
                )
                .alert(Text("Couldn't Pair"), isPresented: Binding { pairingError != nil } set: { if !$0 { pairingError = nil } }) {
                    Button("OK") {}
                } message: {
                    Text(pairingError ?? "")
                }
            }
        }
        .displayStyle(.waves)
        .sheet(isPresented: $scanning) {
            ScannerSheet { code in
                scanning = false
                handle(code)
            }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(model: model, macs: $saved)
        }
        .onOpenURL { handle($0.absoluteString) }
        .onAppear { saved = model.store.macs() }
        .onChange(of: model.mac) { saved = model.store.macs() }
        .onChange(of: model.state) { saved = model.store.macs() }
        .onChange(of: presence.lastSeen) { saved = model.store.macs() }
    }

    private func startDemo() {
        pair { await model.startDemo() }
    }

    private func handle(_ code: String) {
        if code == "remotedisplay://demo" { return startDemo() }
        do {
            let payload = try PairingPayload.parse(code)
            pair { await model.pair(payload) }
        } catch {
            pairingError = String(localized: "That isn't a Remote Display pairing code. Open the Remote Display menu on your Mac and choose Pair iPhone or iPad.")
        }
    }

    /// Connects to a new Mac, then opens its panel.
    private func pair(_ connect: @escaping () async -> Void) {
        pairingError = nil
        pairing = true
        selected = nil
        path = []
        Task {
            await connect()
            pairing = false
            saved = model.store.macs()
            switch model.state {
            case .connected: selected = model.mac
            case .failed(let message): pairingError = message
            default: break
            }
        }
    }

    private func setRoute(_ route: ConnectionRoute, for mac: PairedMac) {
        // At once here; the model saves it and connects again.
        if let index = saved.firstIndex(where: { $0.id == mac.id }) { saved[index].route = route }
        Task { await model.setRoute(route, for: mac) }
    }

    private func forget(_ mac: PairedMac) {
        if model.isDemo, model.mac?.id == mac.id { model.leaveDemo() } else { model.forget(mac) }
        withAnimation { saved = model.store.macs() }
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
                Section("Background") { ThemeSwatches().padding(.vertical, 4) }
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
