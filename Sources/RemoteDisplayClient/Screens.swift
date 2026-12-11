#if os(iOS)
import GameController
import SwiftUI
import RemoteDisplayKit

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
            content
                .navigationTitle(model.mac?.name ?? L("Mac"))
                .toolbar {
                    if let accessory { ToolbarItem(placement: .topBarLeading) { accessory } }
                }
                .navigationDestination(for: StreamTarget.self) { target in
                    StreamScreen(model: model, target: target) { next in
                        if !path.isEmpty { path[path.count - 1] = next }
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.reconnect() } }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .connected:
            OverviewView(model: model, open: { path.append($0) }, openInNewWindow: openInNewWindow)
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

/// Every window, display and app on the Mac, with search.
public struct OverviewView: View {
    @Bindable var model: DisplayModel
    var open: (StreamTarget) -> Void
    var openInNewWindow: ((StreamTarget) -> Void)?
    @State private var search = ""
    @Environment(\.horizontalSizeClass) private var sizeClass

    public init(model: DisplayModel, open: @escaping (StreamTarget) -> Void, openInNewWindow: ((StreamTarget) -> Void)? = nil) {
        self.model = model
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
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if let status = model.status, !status.screenRecording || !status.accessibility {
                    PermissionBanner(status: status)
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
                }
            }
            .padding()
        }
        .searchable(text: $search, prompt: L("Search windows and apps"))
        .refreshable { await model.refresh() }
        .overlay {
            if model.windows.isEmpty, model.status?.screenRecording == true, search.isEmpty {
                ContentUnavailableView(L("No windows"), systemImage: "macwindow", description: Text(L("Open an app below, or on the Mac.")))
            }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(.quaternary.opacity(0.6))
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

/// A whole Mac display: everything on it, the menu bar and Dock included.
struct DisplayCard: View {
    let display: MacDisplay

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [.blue.opacity(0.55), .indigo.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing))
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
        .contentShape(Rectangle())
    }
}

/// One Mac window, full size, with the edit bar and window switching.
///
/// Full screen hides the bars, so the Mac fills the device; turning an iPhone on its side turns it on.
/// A small floating button (which can be dragged anywhere) brings the controls back.
/// With a hardware keyboard the edit bar steps aside, since every key and shortcut goes to the Mac.
public struct StreamScreen: View {
    @Bindable var model: DisplayModel
    @State private var controller: StreamController
    @State private var showsKeyboard = false
    @State private var showsEditBar = GCKeyboard.coalesced == nil
    @State private var zoomed = false
    @State private var resetZoom = 0
    @State private var fullScreen = false
    /// Full screen came from turning the iPhone, so turning it back ends it.
    @State private var fullScreenFromRotation = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    var switchTo: (StreamTarget) -> Void

    public init(model: DisplayModel, target: StreamTarget, switchTo: @escaping (StreamTarget) -> Void) {
        self.model = model
        _controller = State(initialValue: StreamController(target: target, model: model))
        self.switchTo = switchTo
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            StreamRepresentable(
                controller: controller, model: model, showsKeyboard: showsKeyboard,
                showsEditBar: showsEditBar, resetZoom: resetZoom,
                onSwitch: { index in
                    if model.windows.indices.contains(index) { switchTo(.window(model.windows[index].id)) }
                },
                onCycle: { offset in
                    if let next = model.window(after: controller.window, offset: offset) { switchTo(.window(next.id)) }
                },
                onZoomChange: { zoomed = $0 }
            )
            .ignoresSafeArea(fullScreen ? .all : .keyboard)
            .opacity(controller.showsPicture ? 1 : 0)
            overlay
            VStack {
                Spacer()
                if showsEditBar, !fullScreen || showsKeyboard { EditBar(model: model) }
            }
            if fullScreen {
                FullScreenButton(
                    zoomed: zoomed, showsKeyboard: showsKeyboard,
                    exit: { setFullScreen(false) },
                    toggleKeyboard: { showsKeyboard.toggle() },
                    fit: { resetZoom += 1 }
                )
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar(fullScreen ? .hidden : .automatic, for: .navigationBar)
        .toolbar(fullScreen ? .hidden : .automatic, for: .tabBar)
        .animation(.easeInOut(duration: 0.2), value: fullScreen)
        .onAppear {
            if verticalSizeClass == .compact { setFullScreen(true, fromRotation: true) }
        }
        .onChange(of: verticalSizeClass) { _, size in
            if size == .compact, !fullScreen {
                setFullScreen(true, fromRotation: true)
            } else if size != .compact, fullScreenFromRotation {
                setFullScreen(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in showsEditBar = false }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect)) { _ in showsEditBar = true }
        .toolbar {
            ToolbarItem(placement: .principal) { switcher }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if zoomed {
                    Button(L("Fit to Screen"), systemImage: "arrow.down.right.and.arrow.up.left") { resetZoom += 1 }
                }
                Button(L("Full Screen"), systemImage: "arrow.up.left.and.arrow.down.right") { setFullScreen(true) }
                Button(showsKeyboard ? L("Hide Keyboard") : L("Show Keyboard"), systemImage: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard") {
                    showsKeyboard.toggle()
                }
                Menu(L("More"), systemImage: "ellipsis.circle") {
                    Toggle(L("Edit Bar"), systemImage: "command", isOn: $showsEditBar)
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
                        controller.close()
                        Task { await controller.open() }
                    }
                }
            }
        }
        .onChange(of: model.preferences) { _, _ in controller.applyPreferences() }
        .onDisappear { controller.close() }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    @ViewBuilder private var overlay: some View {
        switch controller.state {
        case .opening:
            ProgressView().tint(.white)
        case .live where !controller.showsPicture:
            ProgressView().tint(.white)
        case .ended(let message):
            VStack(spacing: 12) {
                Text(message).foregroundStyle(.white).multilineTextAlignment(.center)
                Button(L("Try Again")) { Task { await controller.open() } }.buttonStyle(.borderedProminent)
            }
            .padding()
        default:
            EmptyView()
        }
    }

    private func setFullScreen(_ on: Bool, fromRotation: Bool = false) {
        fullScreen = on
        fullScreenFromRotation = on && fromRotation
    }

    private var switcher: some View {
        Menu {
            if !model.displays.isEmpty {
                Section {
                    ForEach(model.displays) { display in
                        Button(display.name, systemImage: "display") { switchTo(.display(display.id)) }
                    }
                }
            }
            ForEach(Array(model.windows.prefix(30).enumerated()), id: \.element.id) { index, window in
                Button {
                    switchTo(.window(window.id))
                } label: {
                    Text(window.displayTitle)
                    Text(index < 9 ? "\(window.appName) · ⌘\(index + 1)" : window.appName)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(controller.title).font(.headline).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.bold())
            }
        }
        .task { await model.refreshWindows() }
    }
}

/// The one control left in full screen: a small button to drag out of the way, with the controls in its menu.
struct FullScreenButton: View {
    var zoomed: Bool
    var showsKeyboard: Bool
    var exit: () -> Void
    var toggleKeyboard: () -> Void
    var fit: () -> Void
    @AppStorage("remoteDisplay.fullScreenButton.x") private var x = 0.94
    @AppStorage("remoteDisplay.fullScreenButton.y") private var y = 0.12
    @State private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            Menu {
                Button(L("Exit Full Screen"), systemImage: "arrow.down.right.and.arrow.up.left", action: exit)
                Button(showsKeyboard ? L("Hide Keyboard") : L("Show Keyboard"),
                       systemImage: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard", action: toggleKeyboard)
                if zoomed {
                    Button(L("Fit to Screen"), systemImage: "rectangle.arrowtriangle.2.inward", action: fit)
                }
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
struct EditBar: View {
    @Bindable var model: DisplayModel

    var body: some View {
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
        .background(.regularMaterial, in: Capsule())
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .fixedSize(horizontal: false, vertical: true)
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
