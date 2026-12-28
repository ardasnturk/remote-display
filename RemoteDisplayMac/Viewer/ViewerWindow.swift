import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// Connect to a Mac: a shelf of the paired Macs, then the windows and displays of the one chosen.
struct ViewerWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @AppStorage(ShelfTheme.key) private var theme = ShelfTheme.sky
    @State private var macs: [PairedMac] = []
    /// The Mac whose page shows; nil for the shelf.
    @State private var selection: String?
    @State private var pairing = false
    @State private var pairingError: String?
    @State private var search = ""
    @State private var asked: SystemAction?
    @State private var monitor = ConnectionMonitor()
    @State private var load = LoadMonitor()

    private var model: DisplayModel { app.viewer }
    private var presence: MacPresence { app.presence }
    private var selected: PairedMac? { macs.first { $0.id == selection } }

    var body: some View {
        Group {
            if let selected { page(selected) } else if macs.isEmpty { welcome } else { shelf }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WaveBackground())
        .frame(minWidth: 720, minHeight: 460)
        .toolbar { toolbar }
        // A link is used once: cancelled, it doesn't come back each time the window opens.
        .sheet(isPresented: $pairing, onDismiss: { app.pendingLink = nil }) {
            PairMacSheet(initialText: app.pendingLink) { payload in
                app.pendingLink = nil
                Task {
                    await model.pair(payload)
                    reload()
                    selection = model.isConnected ? model.mac?.id : nil
                    if case .failed(let message) = model.state { pairingError = message }
                }
            }
        }
        .alert(Text("Couldn't Pair"), isPresented: Binding { pairingError != nil } set: { if !$0 { pairingError = nil } }) {
            Button("OK") {}
        } message: {
            Text(pairingError ?? "")
        }
        .confirming($asked, on: model) { action, mac in
            guard action == .sleep else { return }
            presence.fellAsleep(mac.id)
            selection = nil
        }
        .onChange(of: selection) { _, _ in
            search = ""
            guard let selected else { return }
            Task { await model.connect(selected) }
        }
        .onChange(of: app.pendingLink) { _, link in
            if link != nil { pairing = true }
        }
        .onChange(of: model.mac) { reload() }
        .onChange(of: presence.lastSeen) { reload() }
        .onAppear {
            app.dock.opened()
            reload()
            selection = model.isConnected ? model.mac?.id : nil
            if app.pendingLink != nil { pairing = true }
        }
        .onDisappear { app.dock.closed() }
    }

    /// In the order they were paired, so cards don't jump.
    private func reload() {
        macs = model.store.macs().sorted { $0.pairedAt < $1.pairedAt }
    }

    // MARK: Shelf

    private var welcome: some View {
        ContentUnavailableView {
            Label("No Mac Paired Yet", systemImage: "desktopcomputer")
        } description: {
            Text("On the Mac you want to use, open Remote Display, choose Pair iPhone or iPad…, click Copy Link, then paste the link here.")
        } actions: {
            Button("Pair a Mac…") { pairing = true }
                .buttonStyle(.borderedProminent)
        }
        .navigationTitle(Text("My Macs"))
    }

    private var shelf: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 18)], alignment: .leading, spacing: 18) {
                ForEach(macs) { mac in
                    MacCard(mac: mac, connected: model.isConnected && model.mac?.id == mac.id, isDemo: false,
                            presence: presence.states[mac.id], open: { selection = mac.id }, forget: { forget(mac) })
                }
            }
            .padding(24)
        }
        .navigationTitle(Text("My Macs"))
        .task(id: macs.map { "\($0.id) \($0.route?.rawValue ?? "")" }) { await presence.watch(macs) }
    }

    // MARK: One Mac

    private func page(_ mac: PairedMac) -> some View {
        // The model may still hold the Mac used before this one.
        let current = model.mac?.id == mac.id
        let ready = current && model.isConnected
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(mac, ready: ready)
                if ready {
                    if model.reportsLoad {
                        LoadView(monitor: load).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    targets
                } else if current, case .failed(let message) = model.state {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Can't Connect", systemImage: "exclamationmark.triangle").font(.headline)
                        Text(message).fixedSize(horizontal: false, vertical: true)
                        Button("Try Again") { Task { await model.connect(mac) } }.buttonStyle(.borderedProminent)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .padding(24)
        }
        .searchable(text: $search, placement: .toolbar, prompt: Text("Search Windows"))
        .navigationTitle(mac.name)
        .task(id: ready) { if ready { await monitor.run(model) } }
        .task(id: ready && model.reportsLoad) { if ready { await load.run(model) } }
    }

    private func header(_ mac: PairedMac, ready: Bool) -> some View {
        HStack(spacing: 20) {
            MacArt(kind: mac.kind, width: 104)
            VStack(alignment: .leading, spacing: 4) {
                Text(mac.name).font(.title2.bold())
                HStack(spacing: 6) {
                    if ready {
                        Circle().fill(.green).frame(width: 7, height: 7)
                        Text(model.path?.summary(milliseconds: monitor.milliseconds) ?? "").monospacedDigit()
                    } else if case .failed = model.state {
                        Text("Not connected")
                    } else if model.state == .idle {
                        Text("Not connected")
                    } else {
                        ProgressView().controlSize(.mini)
                        Text("Connecting…")
                    }
                }
                .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    if let detail = mac.modelDetail { Text(detail) }
                    if mac.health != nil { MacFacts(mac: mac, live: ready) }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Picker("Connection", selection: Binding(get: { mac.route ?? .automatic }, set: { setRoute($0, for: mac) })) {
                ForEach(ConnectionRoute.allCases.filter { mac.offers($0) || $0 == mac.route }, id: \.self) { route in
                    Label(route.title, systemImage: route.symbol).tag(route)
                }
            }
            .fixedSize()
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder private var targets: some View {
        banners
        if !filteredDisplays.isEmpty {
            section(title: "Displays") {
                ForEach(filteredDisplays) { display in
                    TargetCard(title: display.name, subtitle: nil, image: nil, systemImage: "display") {
                        openWindow(id: "stream", value: StreamTarget.display(display.id))
                    }
                }
            }
        }
        section(title: "Windows") {
            ForEach(filteredWindows) { window in
                TargetCard(title: window.displayTitle, subtitle: window.appName,
                           image: model.thumbnails[window.id] ?? model.icon(window.bundleId), systemImage: "macwindow") {
                    openWindow(id: "stream", value: StreamTarget.window(window.id))
                }
                .onAppear { model.loadThumbnail(window) }
            }
        }
        if filteredWindows.isEmpty, model.status?.screenRecording != false, !model.captureRefused {
            Group {
                if search.isEmpty { Text("No windows are open on that Mac.") } else { Text("No windows match.") }
            }
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var banners: some View {
        if model.captureRefused {
            Banner(Text("The other Mac isn't letting Remote Display see its screen. Quit Remote Display on that Mac and open it again."))
        } else if model.status?.screenRecording == false {
            Banner(Text("Screen Recording is off for Remote Display on the other Mac. Turn it on there in System Settings → Privacy & Security."))
        }
        if model.status?.accessibility == false {
            Banner(Text("Accessibility is off for Remote Display on the other Mac, so clicks and typing won't reach it. Turn it on there in System Settings → Privacy & Security."))
        }
    }

    private func section<Content: View>(title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 14)], spacing: 14) {
                content()
            }
        }
    }

    private var filteredWindows: [MacWindow] {
        guard !search.isEmpty else { return model.windows }
        return model.windows.filter { $0.title.localizedStandardContains(search) || $0.appName.localizedStandardContains(search) }
    }

    private var filteredDisplays: [MacDisplay] {
        search.isEmpty ? model.displays : []
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if selection != nil {
            ToolbarItem(placement: .navigation) {
                Button { selection = nil } label: { Label("My Macs", systemImage: "chevron.backward") }
            }
        }
        ToolbarItemGroup {
            if selection == nil {
                Menu {
                    Picker("Background", selection: $theme) {
                        ForEach(ShelfTheme.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Background", systemImage: "paintpalette")
                }
                Button { pairing = true } label: { Label("Pair a Mac…", systemImage: "plus") }
            }
            Menu {
                Picker("Picture", selection: Binding(get: { model.preferences.quality }, set: { model.preferences.quality = $0 })) {
                    Text("Automatic").tag(PictureQuality.automatic)
                    Text("High").tag(PictureQuality.high)
                    Text("Balanced").tag(PictureQuality.balanced)
                    Text("Data Saver").tag(PictureQuality.saver)
                }
                Picker("Frame Rate", selection: Binding(get: { model.preferences.fps }, set: { model.preferences.fps = $0 })) {
                    Text("60 fps").tag(60)
                    Text("30 fps").tag(30)
                }
                Toggle("Resize Windows to Fit", isOn: Binding(get: { model.preferences.fitWindows }, set: { model.preferences.fitWindows = $0 }))
            } label: {
                Label("Picture", systemImage: "slider.horizontal.3")
            }
            if selection != nil, model.isConnected {
                if !model.actions.isEmpty {
                    Menu {
                        ForEach(model.actions, id: \.self) { action in
                            Button { asked = action } label: { Label(action.title, systemImage: action.symbol) }
                        }
                    } label: {
                        Label("Power", systemImage: "power")
                    }
                }
                Button {
                    Task { await model.refreshWindows() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Button {
                    model.disconnect()
                    selection = nil
                } label: {
                    Label("Disconnect", systemImage: "xmark.circle")
                }
            }
        }
    }

    private func forget(_ mac: PairedMac) {
        model.forget(mac)
        withAnimation { reload() }
        if selection == mac.id { selection = nil }
    }

    private func setRoute(_ route: ConnectionRoute, for mac: PairedMac) {
        // At once here; the model saves it and connects again.
        if let index = macs.firstIndex(where: { $0.id == mac.id }) { macs[index].route = route }
        Task { await model.setRoute(route, for: mac) }
    }
}

/// A window or display to open.
private struct TargetCard: View {
    let title: String
    let subtitle: String?
    let image: PlatformImage?
    let systemImage: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.06))
                    if let image {
                        Image(nsImage: image).resizable().scaledToFit().padding(6)
                    } else {
                        Image(systemName: systemImage).font(.system(size: 34)).foregroundStyle(.secondary)
                    }
                }
                .frame(height: 120)
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }
}

private struct Banner: View {
    let text: Text

    init(_ text: Text) { self.text = text }

    var body: some View {
        Label { text } icon: { Image(systemName: "exclamationmark.triangle.fill") }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Paste the link copied on the other Mac.
struct PairMacSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let initialText: String?
    let pair: (PairingPayload) -> Void
    @State private var text = ""
    @State private var problem: PairingLink.Problem?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Pair a Mac").font(.title2.bold())
            Text("On the Mac you want to use, open Remote Display, choose Pair iPhone or iPad… and click Copy Link. Then paste the link here. Both Macs need to be on the same network or on Tailscale.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("remotedisplay://pair?d=…", text: $text, axis: .vertical)
                .lineLimit(3...5)
                .textFieldStyle(.roundedBorder)
                .font(.callout.monospaced())
            if let problem {
                message(problem).foregroundStyle(.red).font(.callout)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Pair") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 460)
        .onAppear {
            if let initialText {
                text = initialText
            } else if let clip = SystemClipboard.string, (try? PairingLink.payload(from: clip, ownMacId: nil)) != nil {
                // Universal Clipboard brings the link from the other Mac.
                text = clip
            }
        }
    }

    private func submit() {
        do {
            let payload = try PairingLink.payload(from: text, ownMacId: app.host?.macId, allowOwnMac: app.allowsOwnMac)
            dismiss()
            pair(payload)
        } catch {
            problem = error
        }
    }

    private func message(_ problem: PairingLink.Problem) -> Text {
        switch problem {
        case .notALink: Text("That isn't a pairing link. On the other Mac, choose Pair iPhone or iPad… and click Copy Link.")
        case .expired: Text("This link has expired. Copy a new one on the other Mac.")
        case .ownMac: Text("That's this Mac's own link. Copy the link on the Mac you want to use.")
        }
    }
}
