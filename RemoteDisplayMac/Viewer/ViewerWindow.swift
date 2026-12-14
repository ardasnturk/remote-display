import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// Connect to a Mac: the paired Macs, and the windows and displays of the one in use.
struct ViewerWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @State private var macs: [PairedMac] = []
    @State private var selection: String?
    @State private var pairing = false
    @State private var search = ""

    private var model: DisplayModel { app.viewer }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Macs") {
                    ForEach(macs) { mac in
                        Label(mac.name, systemImage: "desktopcomputer")
                            .tag(mac.id)
                            .contextMenu {
                                Button("Forget This Mac", role: .destructive) { forget(mac) }
                            }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    pairing = true
                } label: {
                    Label("Pair a Mac…", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            detail
        }
        .frame(minWidth: 720, minHeight: 460)
        .toolbar { toolbar }
        // A link is used once: cancelled, it doesn't come back each time the window opens.
        .sheet(isPresented: $pairing, onDismiss: { app.pendingLink = nil }) {
            PairMacSheet(initialText: app.pendingLink) { payload in
                app.pendingLink = nil
                Task {
                    await model.pair(payload)
                    macs = model.store.macs()
                    selection = model.mac?.id
                }
            }
        }
        .onChange(of: selection) { _, id in
            guard let id, let mac = macs.first(where: { $0.id == id }) else { return }
            Task { await model.connect(mac) }
        }
        .onChange(of: app.pendingLink) { _, link in
            if link != nil { pairing = true }
        }
        .onAppear {
            app.dock.opened()
            macs = model.store.macs()
            selection = model.mac?.id
            if app.pendingLink != nil { pairing = true }
        }
        .onDisappear { app.dock.closed() }
    }

    // MARK: Detail

    @ViewBuilder private var detail: some View {
        switch model.state {
        case .idle where macs.isEmpty:
            ContentUnavailableView {
                Label("No Mac Paired Yet", systemImage: "desktopcomputer")
            } description: {
                Text("On the Mac you want to use, open Remote Display, choose Pair iPhone or iPad…, click Copy Link, then paste the link here.")
            } actions: {
                Button("Pair a Mac…") { pairing = true }
                    .buttonStyle(.borderedProminent)
            }
        case .idle:
            ContentUnavailableView("Choose a Mac", systemImage: "desktopcomputer",
                                   description: Text("Pick a Mac on the left to see its windows."))
        case .connecting:
            ProgressView("Connecting to \(model.mac?.name ?? "Mac")…")
        case .failed(let message):
            ContentUnavailableView {
                Label("Can't Connect", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Try Again") { Task { await model.reconnect() } }
            }
        case .connected:
            connected
        }
    }

    private var connected: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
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
            .padding(20)
        }
        .searchable(text: $search, placement: .toolbar, prompt: Text("Search Windows"))
        .navigationTitle(model.mac?.name ?? "")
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
        ToolbarItemGroup {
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
            if model.isConnected {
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
        macs = model.store.macs()
        if selection == mac.id { selection = nil }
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
                    RoundedRectangle(cornerRadius: 10).fill(.quaternary)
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
            .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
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
