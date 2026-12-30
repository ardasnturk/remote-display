#if os(iOS)
import GameController
import SwiftUI
import RemoteDisplayKit

/// How the overview is dressed. The Remote Display app uses the system look; Remote Code puts
/// its own background and glass cards behind the same screens.
public struct DisplayStyle {
    /// Drawn behind the overview; nil for the plain grouped background.
    public var background: AnyView?
    /// Fill behind window pictures.
    public var cardFill: AnyShapeStyle
    /// Fill of the whole-screen cards.
    public var screenFill: AnyShapeStyle
    /// Fill of a panel around each picture and its name; nil for no panel.
    public var panel: AnyShapeStyle?

    public init(background: AnyView? = nil, cardFill: AnyShapeStyle, screenFill: AnyShapeStyle, panel: AnyShapeStyle? = nil) {
        self.panel = panel
        self.background = background
        self.cardFill = cardFill
        self.screenFill = screenFill
    }

    public static var standard: DisplayStyle {
        DisplayStyle(
            cardFill: AnyShapeStyle(.quaternary.opacity(0.6)),
            screenFill: AnyShapeStyle(LinearGradient(colors: [.blue.opacity(0.55), .indigo.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
    }
}

/// The panel around a card, when the style has one.
private struct CardPanel: ViewModifier {
    @Environment(\.displayStyle) private var style

    func body(content: Content) -> some View {
        content
            .padding(style.panel == nil ? 0 : 10)
            .background(style.panel ?? AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension EnvironmentValues {
    @Entry var displayStyle = DisplayStyle.standard
}

public extension View {
    /// Dresses the Display screens inside, e.g. in a host app's own look.
    func displayStyle(_ style: DisplayStyle) -> some View {
        environment(\.displayStyle, style)
    }
}

/// Overview and streams for one Mac. Remote Code shows this in its Display tab; the Remote Display
/// app shows it after a Mac is chosen.
public struct DisplayRootView: View {
    @Bindable var model: DisplayModel
    /// Opens a target in a new iPad window, when the app supports it.
    var openInNewWindow: ((StreamTarget) -> Void)?
    var accessory: AnyView?
    @State private var path: [StreamTarget] = []
    @Environment(\.scenePhase) private var scenePhase

    public init(model: DisplayModel, openInNewWindow: ((StreamTarget) -> Void)? = nil, accessory: AnyView? = nil) {
        self.model = model
        self.openInNewWindow = openInNewWindow
        self.accessory = accessory
    }

    public var body: some View {
        NavigationStack(path: $path) {
            DisplayContentView(model: model, open: { path.append($0) }, openInNewWindow: openInNewWindow)
                .toolbar {
                    if let accessory { ToolbarItem(placement: .topBarLeading) { accessory } }
                }
                .navigationDestination(for: StreamTarget.self) { target in
                    StreamScreen(model: model, target: target)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.reconnect() } }
        }
    }
}

/// The overview of one Mac, or how connecting to it goes, for an app with its own navigation.
public struct DisplayContentView: View {
    @Bindable var model: DisplayModel
    var startAt: OverviewSection?
    var open: (StreamTarget) -> Void
    var openInNewWindow: ((StreamTarget) -> Void)?

    public init(model: DisplayModel, startAt: OverviewSection? = nil, open: @escaping (StreamTarget) -> Void, openInNewWindow: ((StreamTarget) -> Void)? = nil) {
        self.model = model
        self.startAt = startAt
        self.open = open
        self.openInNewWindow = openInNewWindow
    }

    public var body: some View {
        content.navigationTitle(model.mac?.name ?? L("Mac"))
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .connected:
            OverviewView(model: model, startAt: startAt, open: open, openInNewWindow: openInNewWindow)
        case .connecting, .idle:
            ProgressView(L("Connecting…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView {
                Label(L("Can't reach the Mac"), systemImage: "desktopcomputer.trianglebadge.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button(L("Try Again")) { Task { await model.reconnect() } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

/// A part of the overview to start at.
public enum OverviewSection: Hashable, Sendable {
    case apps
}

/// Every window, display and app on the Mac, with search.
public struct OverviewView: View {
    @Bindable var model: DisplayModel
    var open: (StreamTarget) -> Void
    var openInNewWindow: ((StreamTarget) -> Void)?
    var startAt: OverviewSection?
    @State private var search = ""
    @State private var started = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.displayStyle) private var style

    public init(model: DisplayModel, startAt: OverviewSection? = nil, open: @escaping (StreamTarget) -> Void, openInNewWindow: ((StreamTarget) -> Void)? = nil) {
        self.model = model
        self.startAt = startAt
        self.open = open
        self.openInNewWindow = openInNewWindow
    }

    private var windows: [MacWindow] {
        guard !search.isEmpty else { return model.windows }
        return model.windows.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.appName.localizedCaseInsensitiveContains(search) }
    }

    private var apps: [MacApp] {
        let open = Set(model.windows.compactMap(\.bundleId))
        let list = model.apps.filter { !open.contains($0.bundleId) }
        guard !search.isEmpty else { return list }
        return list.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    public var body: some View {
        ScrollViewReader { proxy in
            list.onChange(of: apps.isEmpty, initial: true) { _, empty in
                // The apps arrive after the windows. Only the first time: later the list stays put.
                guard !empty, !started, let startAt else { return }
                started = true
                Task { proxy.scrollTo(startAt, anchor: .top) }
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let status = model.status, !status.screenRecording || !status.accessibility {
                    PermissionBanner(status: status)
                } else if model.captureRefused {
                    CaptureRefusedBanner()
                }
                if let error = model.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .onTapGesture { model.lastError = nil }
                }
                if search.isEmpty, !model.displays.isEmpty {
                    section(L("Whole Screen"), count: model.displays.count) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 230 : 160), spacing: 14)], spacing: 14) {
                            ForEach(model.displays) { display in
                                Button { open(.display(display.id)) } label: {
                                    DisplayCard(display: display)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(L("Open"), systemImage: "display") { open(.display(display.id)) }
                                    if let openInNewWindow {
                                        Button(L("Open in New Window"), systemImage: "rectangle.badge.plus") { openInNewWindow(.display(display.id)) }
                                    }
                                }
                            }
                        }
                    }
                }
                section(L("Windows"), count: windows.count) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 230 : 160), spacing: 14)], spacing: 18) {
                        ForEach(Array(windows.enumerated()), id: \.element.id) { index, window in
                            WindowCard(model: model, window: window, shortcut: index < 9 ? index + 1 : nil)
                                .onTapGesture { open(.window(window.id)) }
                                .contextMenu {
                                    Button(L("Open"), systemImage: "macwindow") { open(.window(window.id)) }
                                    if let openInNewWindow {
                                        Button(L("Open in New Window"), systemImage: "rectangle.badge.plus") { openInNewWindow(.window(window.id)) }
                                    }
                                }
                        }
                    }
                }
                if model.windows.isEmpty, model.status?.screenRecording == true, !model.captureRefused, search.isEmpty {
                    ContentUnavailableView(L("No windows"), systemImage: "macwindow", description: Text(L("Open an app below, or on the Mac.")))
                        .frame(maxWidth: .infinity)
                }
                if !apps.isEmpty {
                    section(L("Apps"), count: apps.count) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 16) {
                            ForEach(apps) { app in
                                Button { Task { await model.launch(app) } } label: {
                                    VStack(spacing: 6) {
                                        AppIconView(image: model.icon(app.bundleId), size: 48)
                                        Text(app.name)
                                            .font(.caption)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .id(OverviewSection.apps)
                }
            }
            .padding()
        }
        .background {
            if let background = style.background { background }
        }
        .searchable(text: $search, prompt: L("Search windows and apps"))
        .refreshable { await model.refresh() }
    }

    @ViewBuilder private func section<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        if count > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title3.bold())
                content()
            }
        }
    }
}

struct WindowCard: View {
    let model: DisplayModel
    let window: MacWindow
    let shortcut: Int?
    @Environment(\.displayStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(style.cardFill)
                if let image = model.thumbnails[window.id] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .padding(6)
                } else {
                    AppIconView(image: model.icon(window.bundleId), size: 40).opacity(0.6)
                }
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if let shortcut {
                    Text(verbatim: "⌘\(shortcut)")
                        .font(.caption2.monospaced().bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.thinMaterial, in: Capsule())
                        .padding(8)
                }
            }
            HStack(spacing: 8) {
                AppIconView(image: model.icon(window.bundleId), size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(window.displayTitle).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text(window.appName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .modifier(CardPanel())
        .contentShape(Rectangle())
        .opacity(window.isOnScreen ? 1 : 0.7)
        .onAppear { model.loadThumbnail(window) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct AppIconView: View {
    let image: UIImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22).fill(.quaternary)
            }
        }
        .frame(width: size, height: size)
    }
}

struct PermissionBanner: View {
    let status: HostStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L("Remote Display needs permission on the Mac"), systemImage: "lock.shield")
                .font(.headline)
            if !status.screenRecording {
                Text(L("Screen Recording, so windows can be shown: System Settings → Privacy & Security → Screen & System Audio Recording."))
            }
            if !status.accessibility {
                Text(L("Accessibility, so you can click and type: System Settings → Privacy & Security → Accessibility."))
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Screen Recording is on, but macOS refuses the running copy of Remote Display on the Mac.
struct CaptureRefusedBanner: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L("The Mac can't show its windows right now"), systemImage: "exclamationmark.triangle")
                .font(.headline)
            Text(L("Quit Remote Display on the Mac and open it again. macOS stops letting it see the screen when it was updated while running."))
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// A whole Mac display: everything on it, the menu bar and Dock included.
struct DisplayCard: View {
    let display: MacDisplay
    @Environment(\.displayStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(style.screenFill)
                Image(systemName: "menubar.dock.rectangle")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.white)
            }
            .aspectRatio(max(1, display.frame.width) / max(1, display.frame.height), contentMode: .fit)
            Text(display.name).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(verbatim: "\(Int(display.frame.width)) × \(Int(display.frame.height))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .modifier(CardPanel())
        .contentShape(Rectangle())
    }
}

/// One or more Mac windows or displays, with the edit bar, window switching and the hold menu.
///
/// Full screen hides the bars, so the Mac fills the device; turning an iPhone on its side turns it on.
/// A small floating button (which can be dragged anywhere) brings the controls back.
/// With a hardware keyboard the edit bar steps aside, since every key and shortcut goes to the Mac.
///
/// Up to four panes share the screen ("Add Window"); the one touched last is active: it takes
/// the keyboard, the title menu and the toolbar buttons.
public struct StreamScreen: View {
    @Bindable var model: DisplayModel
    @State private var panes: [Pane]
    @State private var activeId: UUID
    @State private var zoomedPanes: Set<UUID> = []
    @State private var showsKeyboard = false
    @State private var showsEditBar = GCKeyboard.coalesced == nil
    @State private var fullScreen = false
    @State private var holdMenu: HoldMenu?
    @State private var picker: PanePicker?
    @State private var showsQuickOpen = false
    @State private var unlocker: MacUnlocker
    @AppStorage(ConnectionInfoView.key) private var showsConnection = false
    @AppStorage("remoteDisplay.trackpad") private var trackpad = false

    static let maximumPanes = 4

    public init(model: DisplayModel, target: StreamTarget) {
        self.model = model
        let pane = Pane(controller: StreamController(target: target, model: model))
        _panes = State(initialValue: [pane])
        _activeId = State(initialValue: pane.id)
        _unlocker = State(initialValue: MacUnlocker(model: model))
    }

    private var activePane: Pane { panes.first { $0.id == activeId } ?? panes[0] }
    private var controller: StreamController { activePane.controller }
    private var zoomed: Bool { zoomedPanes.contains(activePane.id) }

    public var body: some View {
        screen
            .navigationTitle(controller.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu { switcherItems }
            .task { await model.refreshWindows() }
            .toolbarBackground(.visible, for: .navigationBar)
            // The bar sits on the black around the picture: light title and buttons.
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar(fullScreen ? .hidden : .automatic, for: .navigationBar)
            .toolbar(fullScreen ? .hidden : .automatic, for: .tabBar)
            .toolbar { toolbarButtons }
            .animation(.easeInOut(duration: 0.2), value: fullScreen)
            .animation(.snappy(duration: 0.3), value: panes.map(\.id))
            .sensoryFeedback(.impact(weight: .medium), trigger: panes.count)
            .sensoryFeedback(.selection, trigger: activeId) { _, _ in panes.count > 1 }
            .modifier(RotationFullScreen(fullScreen: fullScreen, set: setFullScreen))
            .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in showsEditBar = false }
            .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect)) { _ in showsEditBar = true }
            .sheet(item: $picker) { pickerSheet($0) }
            .sheet(isPresented: $showsQuickOpen) {
                QuickOpenView(model: model) { item in
                    showsQuickOpen = false
                    quickOpen(item)
                }
            }
            .unlocking(unlocker, macName: model.mac?.name ?? L("Mac"))
            .animation(.snappy(duration: 0.3), value: trackpad)
            .sensoryFeedback(.impact(weight: .light), trigger: trackpad)
            .onChange(of: model.preferences) { _, _ in panes.forEach { $0.controller.applyPreferences() } }
            .onAppear { panes.forEach { $0.controller.appear() } }
            .onDisappear { panes.forEach { $0.controller.close() } }
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
    }

    private var screen: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    PaneGrid(count: panes.count) { index in
                        paneView(panes[index])
                    }
                    if trackpad, !fullScreen {
                        TrackpadPanel(controller: controller)
                            .frame(height: TrackpadPanel.height(in: proxy.size.height))
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, showsEditBar ? 54 : 0)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .ignoresSafeArea(fullScreen ? .all : .keyboard)
            VStack {
                Spacer()
                if showsEditBar, !fullScreen || showsKeyboard {
                    EditBar(model: model, showsKeyboard: $showsKeyboard, trackpad: $trackpad) { showsQuickOpen = true }
                } else if showsKeyboard {
                    HideKeyboardButton { showsKeyboard = false }
                }
            }
            if model.isLocked {
                Button(L("Unlock"), systemImage: "lock.open.fill") { unlocker.start() }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .disabled(unlocker.busy)
                    .padding(.top, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            if showsConnection {
                ConnectionInfoView(model: model, controller: controller)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            if fullScreen {
                FullScreenButton(
                    model: model, zoomed: zoomed, showsKeyboard: showsKeyboard,
                    canAddWindow: panes.count < Self.maximumPanes, trackpad: $trackpad,
                    exit: { setFullScreen(false) },
                    toggleKeyboard: { showsKeyboard.toggle() },
                    fit: { controller.view?.resetZoom() },
                    addWindow: { picker = .add },
                    quickOpen: { showsQuickOpen = true }
                )
            }
            if let holdMenu {
                HoldMenuView(menu: holdMenu, items: items(for: holdMenu), select: { select($0, in: holdMenu) }, dismiss: { self.holdMenu = nil })
                    .ignoresSafeArea()
            }
        }
    }

    @ToolbarContentBuilder private var toolbarButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if zoomed {
                Button(L("Fit to Screen"), systemImage: "arrow.down.right.and.arrow.up.left") { controller.view?.resetZoom() }
            }
            Button(L("Full Screen"), systemImage: "arrow.up.left.and.arrow.down.right") { setFullScreen(true) }
            Button(showsKeyboard ? L("Hide Keyboard") : L("Show Keyboard"), systemImage: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard") {
                showsKeyboard.toggle()
            }
            moreMenu
        }
    }

    private var moreMenu: some View {
        Menu(L("More"), systemImage: "ellipsis.circle") {
            Section {
                Button(L("Add Window"), systemImage: "plus.rectangle.on.rectangle") { picker = .add }
                    .disabled(panes.count >= Self.maximumPanes)
                if panes.count > 1 {
                    Button(L("Close Pane"), systemImage: "xmark.rectangle") { remove(activePane.id) }
                }
            }
            Section { SpaceButtons(model: model) }
            Button(L("Quick Open"), systemImage: "magnifyingglass") { showsQuickOpen = true }
            Toggle(L("Trackpad"), systemImage: TrackpadPanel.symbol, isOn: $trackpad)
            Toggle(L("Edit Bar"), systemImage: "command", isOn: $showsEditBar)
            Toggle(L("Connection Info"), systemImage: "waveform.path.ecg", isOn: $showsConnection)
            Picker(selection: $model.preferences.quality) {
                Text(L("Automatic")).tag(PictureQuality.automatic)
                Text(L("High")).tag(PictureQuality.high)
                Text(L("Balanced")).tag(PictureQuality.balanced)
                Text(L("Data Saver")).tag(PictureQuality.saver)
            } label: {
                Label(L("Picture Quality"), systemImage: "sparkles.tv")
            }
            Picker(selection: $model.preferences.fps) {
                Text("60 fps").tag(60)
                Text("30 fps").tag(30)
            } label: {
                Label(L("Frame Rate"), systemImage: "speedometer")
            }
            Button(L("Reload"), systemImage: "arrow.clockwise") {
                let controller = controller
                controller.close()
                Task { await controller.open() }
            }
        }
    }

    private func pickerSheet(_ purpose: PanePicker) -> some View {
        NavigationStack {
            OverviewView(model: model) { target in
                picker = nil
                switch purpose {
                case .add: add(target)
                case .replace(let id): replace(id, with: target)
                }
            }
            .navigationTitle(purpose == .add ? L("Add Window") : L("Replace Window"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel"), systemImage: "xmark") { picker = nil }
                }
            }
        }
    }

    // MARK: Panes

    private func paneView(_ pane: Pane) -> some View {
        let active = pane.id == activeId
        let several = panes.count > 1
        return ZStack {
            StreamRepresentable(
                controller: pane.controller, model: model, showsKeyboard: showsKeyboard && active,
                // A sheet's own text field has the keyboard then.
                showsEditBar: showsEditBar, isActive: active && !showsQuickOpen && !unlocker.asks,
                onActivate: { if activeId != pane.id { activeId = pane.id } },
                onHold: { hold(pane.id, $0) },
                onSwitch: { index in
                    if model.windows.indices.contains(index) { switchActive(to: .window(model.windows[index].id)) }
                },
                onCycle: { offset in
                    if let next = model.window(after: pane.controller.window, offset: offset) { switchActive(to: .window(next.id)) }
                },
                onZoomChange: { zoomed in
                    if zoomed { zoomedPanes.insert(pane.id) } else { zoomedPanes.remove(pane.id) }
                }
            )
            .opacity(pane.controller.showsPicture ? 1 : 0)
            // In full screen the whole picture is the trackpad, unless a real one is connected.
            if trackpad, fullScreen, active, GCMouse.mice().isEmpty {
                TrackpadRepresentable(controller: pane.controller)
            }
            stateOverlay(pane.controller)
        }
        .overlay {
            if several, active {
                Rectangle().strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if several {
                HStack(spacing: 6) {
                    Text(pane.controller.title).lineLimit(1)
                    Button(L("Close Pane"), systemImage: "xmark") { remove(pane.id) }
                        .labelStyle(.iconOnly)
                        .font(.caption2.bold())
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.black.opacity(0.55), in: Capsule())
                .padding(8)
                .opacity(active ? 1 : 0.75)
            }
        }
        .clipped()
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    @ViewBuilder private func stateOverlay(_ controller: StreamController) -> some View {
        switch controller.state {
        case .opening:
            ProgressView().tint(.white)
        case .live where !controller.showsPicture:
            ProgressView().tint(.white)
        case .ended(let message):
            VStack(spacing: 12) {
                Text(message).foregroundStyle(.white).multilineTextAlignment(.center)
                Button(L("Try Again")) { Task { await controller.retry() } }.buttonStyle(.borderedProminent)
            }
            .padding()
        default:
            EmptyView()
        }
    }

    private func add(_ target: StreamTarget) {
        if let existing = panes.first(where: { $0.controller.target == target }) {
            activeId = existing.id
            return
        }
        guard panes.count < Self.maximumPanes else { return }
        let pane = Pane(controller: StreamController(target: target, model: model))
        panes.append(pane)
        activeId = pane.id
    }

    /// With a whole screen in the pane, windows and apps come to the front on it; otherwise the
    /// pane shows the window itself.
    private func quickOpen(_ item: QuickOpenItem) {
        let onScreen = if case .display = controller.target { true } else { false }
        let id = activeId
        switch item {
        case .display(let display):
            switchActive(to: .display(display.id))
        case .window(let window):
            if onScreen { model.send(.focus(windowId: window.id)) } else { switchActive(to: .window(window.id)) }
        case .app(let app):
            Task {
                await model.launch(app)
                guard !onScreen else { return }
                // A large app takes a few seconds to show its first window.
                for _ in 0..<8 {
                    if let window = model.windows.first(where: { $0.bundleId == app.bundleId }) {
                        // Unless something else was chosen meanwhile.
                        if activeId == id { replace(id, with: .window(window.id)) }
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(700))
                    await model.refreshWindows()
                }
            }
        }
    }

    private func replace(_ id: UUID, with target: StreamTarget) {
        guard let index = panes.firstIndex(where: { $0.id == id }), panes[index].controller.target != target else { return }
        if let existing = panes.first(where: { $0.controller.target == target }) {
            activeId = existing.id
            return
        }
        panes[index].controller.close()
        panes[index].controller = StreamController(target: target, model: model)
        zoomedPanes.remove(id)
        activeId = id
    }

    private func switchActive(to target: StreamTarget) {
        replace(activeId, with: target)
    }

    private func remove(_ id: UUID) {
        guard panes.count > 1, let index = panes.firstIndex(where: { $0.id == id }) else { return }
        panes[index].controller.close()
        panes.remove(at: index)
        zoomedPanes.remove(id)
        if activeId == id { activeId = panes[min(index, panes.count - 1)].id }
    }

    private func setFullScreen(_ on: Bool) {
        fullScreen = on
    }

    // MARK: Hold menu

    private func hold(_ paneId: UUID, _ event: HoldEvent) {
        switch event {
        case .began(let location, let content):
            holdMenu = HoldMenu(paneId: paneId, location: location, content: content)
        case .moved(let point):
            holdMenu?.finger = point
        case .ended(let point):
            guard var menu = holdMenu else { return }
            menu.finger = nil
            menu.lift = point
            holdMenu = menu
        }
    }

    private func items(for menu: HoldMenu) -> [HoldItem] {
        switch menu.page {
        case .root:
            return [
                HoldItem(.page(.clicks), L("Clicks"), "cursorarrow.click.2"),
                HoldItem(.page(.edit), L("Edit"), "pencil.and.scribble"),
                HoldItem(.page(.spaces), L("Spaces"), "rectangle.3.group"),
                HoldItem(.page(.view), L("View"), "eye"),
                HoldItem(.page(.windows), L("Windows"), "macwindow.on.rectangle"),
            ]
        case .clicks:
            return [
                HoldItem(.rightClick, L("Right Click"), "contextualmenu.and.cursorarrow"),
                HoldItem(.doubleClick, L("Double Click"), "cursorarrow.click.2"),
                HoldItem(.tripleClick, L("Triple Click"), "text.line.first.and.arrowtriangle.forward"),
            ]
        case .edit:
            return [
                HoldItem(.copy, L("Copy"), "doc.on.doc"),
                HoldItem(.paste, L("Paste"), "doc.on.clipboard"),
                HoldItem(.cut, L("Cut"), "scissors"),
                HoldItem(.selectAll, L("Select All"), "character.textbox"),
                HoldItem(.undo, L("Undo"), "arrow.uturn.backward"),
                HoldItem(.redo, L("Redo"), "arrow.uturn.forward"),
            ]
        case .spaces:
            return [
                HoldItem(.space(.previous), L("Previous Space"), "chevron.left.2"),
                HoldItem(.space(.overview), L("Mission Control"), "rectangle.3.group"),
                HoldItem(.space(.next), L("Next Space"), "chevron.right.2"),
            ]
        case .view:
            var items = [HoldItem(.zoomIn, L("Zoom In"), "plus.magnifyingglass")]
            if zoomedPanes.contains(menu.paneId) { items.append(HoldItem(.fit, L("Fit to Screen"), "arrow.down.right.and.arrow.up.left")) }
            items.append(HoldItem(.keyboard, showsKeyboard ? L("Hide Keyboard") : L("Show Keyboard"), showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard"))
            items.append(HoldItem(.fullScreen, fullScreen ? L("Exit Full Screen") : L("Full Screen"),
                                  fullScreen ? "arrow.down.right.and.arrow.up.left.rectangle" : "arrow.up.left.and.arrow.down.right.rectangle"))
            return items
        case .windows:
            var items: [HoldItem] = []
            if panes.count < Self.maximumPanes { items.append(HoldItem(.addWindow, L("Add Window"), "plus.rectangle.on.rectangle")) }
            items.append(HoldItem(.replaceWindow, L("Replace Window"), "arrow.left.arrow.right.square"))
            if panes.count > 1 { items.append(HoldItem(.closePane, L("Close Pane"), "xmark.rectangle")) }
            return items
        }
    }

    private func select(_ action: HoldAction, in menu: HoldMenu) {
        if case .page(let page) = action {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                holdMenu?.page = page
                holdMenu?.lift = nil
            }
            return
        }
        holdMenu = nil
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        guard let pane = panes.first(where: { $0.id == menu.paneId }) else { return }
        let controller = pane.controller
        activeId = pane.id
        switch action {
        case .page:
            break
        case .rightClick:
            click(controller, at: menu.content, button: .right, count: 1)
        case .doubleClick:
            click(controller, at: menu.content, button: .left, count: 2)
        case .tripleClick:
            click(controller, at: menu.content, button: .left, count: 3)
        case .copy: edit(controller) { model.press(MacKey.c, .command) }
        case .paste: edit(controller) { model.paste() }
        case .cut: edit(controller) { model.press(MacKey.x, .command) }
        case .selectAll: edit(controller) { model.press(MacKey.a, .command) }
        case .undo: edit(controller) { model.press(MacKey.z, .command) }
        case .redo: edit(controller) { model.press(MacKey.z, [.command, .shift]) }
        case .space(let move):
            model.moveSpace(move)
        case .zoomIn:
            controller.view?.zoomIn(at: menu.content)
        case .fit:
            controller.view?.resetZoom()
        case .keyboard:
            showsKeyboard.toggle()
        case .fullScreen:
            setFullScreen(!fullScreen)
        case .addWindow:
            picker = .add
        case .replaceWindow:
            picker = .replace(pane.id)
        case .closePane:
            remove(pane.id)
        }
    }

    /// Clicks `count` times at `point` (0…1) of the pane, as a Mac mouse would.
    private func click(_ controller: StreamController, at point: CGPoint, button: PointerInput.Button, count: Int) {
        guard let id = controller.streamId else { return }
        let modifiers = model.takeModifiers()
        model.send(.pointer(PointerInput(streamId: id, action: .move, x: point.x, y: point.y, modifiers: modifiers)))
        for click in 1...count {
            model.send(.pointer(PointerInput(streamId: id, action: .down, button: button, x: point.x, y: point.y, clickCount: click, modifiers: modifiers)))
            model.send(.pointer(PointerInput(streamId: id, action: .up, button: button, x: point.x, y: point.y, clickCount: click, modifiers: modifiers)))
        }
    }

    /// Runs an edit shortcut in the pane's window, bringing it to the front first when other
    /// panes share the screen.
    private func edit(_ controller: StreamController, _ action: @escaping @MainActor () -> Void) {
        guard panes.count > 1, case .window(let windowId) = controller.target else {
            action()
            return
        }
        model.send(.focus(windowId: windowId))
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            action()
        }
    }

    /// The title's menu: every display and window, to show in the active pane.
    @ViewBuilder private var switcherItems: some View {
        if !model.displays.isEmpty {
            Section {
                ForEach(model.displays) { display in
                    Button(display.name, systemImage: "display") { switchActive(to: .display(display.id)) }
                }
            }
        }
        ForEach(Array(model.windows.prefix(30).enumerated()), id: \.element.id) { index, window in
            Button {
                switchActive(to: .window(window.id))
            } label: {
                Text(window.displayTitle)
                Text(index < 9 ? "\(window.appName) · ⌘\(index + 1)" : window.appName)
            }
        }
        if panes.count < Self.maximumPanes {
            Section {
                Button(L("Add Window"), systemImage: "plus.rectangle.on.rectangle") { picker = .add }
            }
        }
    }
}

/// Turning an iPhone on its side turns full screen on; turning it back ends it, if that's how it began.
private struct RotationFullScreen: ViewModifier {
    var fullScreen: Bool
    var set: (Bool) -> Void
    @State private var fromRotation = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content
            .onAppear {
                if verticalSizeClass == .compact { fromRotation = true; set(true) }
            }
            .onChange(of: verticalSizeClass) { _, size in
                if size == .compact, !fullScreen {
                    fromRotation = true
                    set(true)
                } else if size != .compact, fromRotation {
                    fromRotation = false
                    set(false)
                }
            }
            .onChange(of: fullScreen) { _, on in
                if !on { fromRotation = false }
            }
    }
}

/// Moves between the Mac's desktops and full-screen apps. Three- or four-finger drags do the same.
struct SpaceButtons: View {
    let model: DisplayModel

    var body: some View {
        Button(L("Previous Space"), systemImage: "chevron.left.2") { model.moveSpace(.previous) }
        Button(L("Next Space"), systemImage: "chevron.right.2") { model.moveSpace(.next) }
        Button(L("Mission Control"), systemImage: "rectangle.3.group") { model.moveSpace(.overview) }
    }
}

/// One stream on the screen.
struct Pane: Identifiable {
    let id = UUID()
    var controller: StreamController
}

/// What the window list is opened for.
enum PanePicker: Identifiable, Equatable {
    case add
    case replace(UUID)

    var id: String {
        switch self {
        case .add: "add"
        case .replace(let id): id.uuidString
        }
    }
}

/// Lays out one to four panes: side by side on a wide screen, stacked on a tall one.
struct PaneGrid<Content: View>: View {
    let count: Int
    @ViewBuilder var content: (Int) -> Content

    var body: some View {
        GeometryReader { proxy in
            let frames = Self.frames(count: count, in: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(0..<count, id: \.self) { index in
                    content(index)
                        .frame(width: frames[index].width, height: frames[index].height)
                        .offset(x: frames[index].minX, y: frames[index].minY)
                }
            }
        }
    }

    static func frames(count: Int, in size: CGSize, gap: CGFloat = 2) -> [CGRect] {
        let wide = size.width > size.height
        let full = CGRect(origin: .zero, size: size)
        func split(_ rect: CGRect, _ parts: Int, horizontally: Bool) -> [CGRect] {
            let total = (horizontally ? rect.width : rect.height) - gap * CGFloat(parts - 1)
            let each = total / CGFloat(parts)
            return (0..<parts).map { index in
                let offset = CGFloat(index) * (each + gap)
                return horizontally
                    ? CGRect(x: rect.minX + offset, y: rect.minY, width: each, height: rect.height)
                    : CGRect(x: rect.minX, y: rect.minY + offset, width: rect.width, height: each)
            }
        }
        switch count {
        case ...1:
            return [full]
        case 2:
            return split(full, 2, horizontally: wide)
        case 3:
            // One large pane, the other two beside or below it.
            let halves = split(full, 2, horizontally: wide)
            return [halves[0]] + split(halves[1], 2, horizontally: !wide)
        default:
            let rows = split(full, 2, horizontally: false)
            return rows.flatMap { split($0, 2, horizontally: true) }
        }
    }
}

/// The one control left in full screen: a small button to drag out of the way, with the controls in its menu.
struct FullScreenButton: View {
    let model: DisplayModel
    var zoomed: Bool
    var showsKeyboard: Bool
    var canAddWindow: Bool
    @Binding var trackpad: Bool
    var exit: () -> Void
    var toggleKeyboard: () -> Void
    var fit: () -> Void
    var addWindow: () -> Void
    var quickOpen: () -> Void
    @AppStorage("remoteDisplay.fullScreenButton.x") private var x = 0.94
    @AppStorage("remoteDisplay.fullScreenButton.y") private var y = 0.12
    @State private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            Menu {
                Button(L("Exit Full Screen"), systemImage: "arrow.down.right.and.arrow.up.left", action: exit)
                Button(showsKeyboard ? L("Hide Keyboard") : L("Show Keyboard"),
                       systemImage: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard", action: toggleKeyboard)
                Button(L("Quick Open"), systemImage: "magnifyingglass", action: quickOpen)
                Toggle(L("Trackpad"), systemImage: TrackpadPanel.symbol, isOn: $trackpad)
                if zoomed {
                    Button(L("Fit to Screen"), systemImage: "rectangle.arrowtriangle.2.inward", action: fit)
                }
                if canAddWindow {
                    Button(L("Add Window"), systemImage: "plus.rectangle.on.rectangle", action: addWindow)
                }
                Section { SpaceButtons(model: model) }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.black.opacity(0.45), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.25)))
                    .contentShape(Circle())
            }
            .accessibilityLabel(L("Full Screen"))
            .opacity(drag == .zero ? 0.55 : 0.9)
            .position(x: x * proxy.size.width + drag.width, y: y * proxy.size.height + drag.height)
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { drag = $0.translation }
                    .onEnded { value in
                        let size = proxy.size
                        x = min(0.97, max(0.03, x + value.translation.width / max(1, size.width)))
                        y = min(0.97, max(0.03, y + value.translation.height / max(1, size.height)))
                        drag = .zero
                    }
            )
        }
        .ignoresSafeArea()
    }
}

/// Undo, Cut, Copy, Paste, Select All, arrows, and ⌘ ⌥ ⌃ ⇧ held for the next key or click.
/// Puts the keyboard away when the edit bar is off.
struct HideKeyboardButton: View {
    var hide: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(L("Hide Keyboard"), systemImage: "keyboard.chevron.compact.down") {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                hide()
            }
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 48, height: 40)
                .background(.regularMaterial, in: Capsule())
                .padding(.trailing, 10)
                .padding(.bottom, 6)
        }
    }
}

/// Shortcuts and modifier keys above the keyboard. The keyboard button at its start shows or
/// hides the keyboard; swiping the bar down hides it too.
struct EditBar: View {
    @Bindable var model: DisplayModel
    @Binding var showsKeyboard: Bool
    @Binding var trackpad: Bool
    var quickOpen: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button {
                showsKeyboard.toggle()
            } label: {
                Image(systemName: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(showsKeyboard ? Color.white : Color.primary)
                    .frame(width: 44, height: 34)
                    .background(showsKeyboard ? Color.accentColor : Color.clear, in: Capsule())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 6)
            .accessibilityLabel(showsKeyboard ? L("Hide Keyboard") : L("Show Keyboard"))
            .sensoryFeedback(.impact(weight: .light), trigger: showsKeyboard)
            Button {
                trackpad.toggle()
            } label: {
                Image(systemName: TrackpadPanel.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(trackpad ? Color.white : Color.primary)
                    .frame(width: 40, height: 34)
                    .background(trackpad ? Color.accentColor : Color.clear, in: Capsule())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Trackpad"))
            .accessibilityAddTraits(trackpad ? .isSelected : [])
            key("magnifyingglass", L("Quick Open"), action: quickOpen)
            Divider().frame(height: 22).padding(.leading, 4)
            keys
        }
        .background(.regularMaterial, in: Capsule())
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .fixedSize(horizontal: false, vertical: true)
        .simultaneousGesture(
            DragGesture(minimumDistance: 16).onEnded { drag in
                if showsKeyboard, drag.translation.height > 24, abs(drag.translation.height) > abs(drag.translation.width) {
                    showsKeyboard = false
                }
            }
        )
    }

    private var keys: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                key("arrow.uturn.backward", L("Undo")) { model.press(MacKey.z, .command) }
                key("scissors", L("Cut")) { model.press(MacKey.x, .command) }
                key("doc.on.doc", L("Copy")) { model.press(MacKey.c, .command) }
                key("doc.on.clipboard", L("Paste")) { model.paste() }
                key("character.textbox", L("Select All")) { model.press(MacKey.a, .command) }
                Divider().frame(height: 22)
                key("escape", L("Escape")) { model.press(MacKey.escape) }
                key("arrow.right.to.line", L("Tab")) { model.press(MacKey.tab) }
                key("arrow.left", L("Left")) { model.press(MacKey.left) }
                key("arrow.up", L("Up")) { model.press(MacKey.up) }
                key("arrow.down", L("Down")) { model.press(MacKey.down) }
                key("arrow.right", L("Right")) { model.press(MacKey.right) }
                Divider().frame(height: 22)
                modifier("command", L("Command"), .command)
                modifier("option", L("Option"), .option)
                modifier("control", L("Control"), .control)
                modifier("shift", L("Shift"), .shift)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }

    private func key(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 40, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func modifier(_ symbol: String, _ label: String, _ modifier: Modifiers) -> some View {
        let on = model.stickyModifiers.contains(modifier)
        return Button {
            if on { model.stickyModifiers.remove(modifier) } else { model.stickyModifiers.insert(modifier) }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 34)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
#endif
