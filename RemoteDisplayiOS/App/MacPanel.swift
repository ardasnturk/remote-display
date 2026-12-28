import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// One Mac: what to open on it, and the way to reach it. Connects as soon as it appears.
struct MacPanel: View {
    @Bindable var model: DisplayModel
    let mac: PairedMac
    let isDemo: Bool
    let setRoute: (ConnectionRoute) -> Void
    /// The Mac was locked or put to sleep.
    let acted: (SystemAction) -> Void
    let open: (ShelfDestination) -> Void
    @State private var monitor = ConnectionMonitor()
    @State private var load = LoadMonitor()
    @State private var asked: SystemAction?
    @State private var unlocker: MacUnlocker
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    init(model: DisplayModel, mac: PairedMac, isDemo: Bool, setRoute: @escaping (ConnectionRoute) -> Void,
         acted: @escaping (SystemAction) -> Void, open: @escaping (ShelfDestination) -> Void) {
        self.model = model
        self.mac = mac
        self.isDemo = isDemo
        self.setRoute = setRoute
        self.acted = acted
        self.open = open
        _unlocker = State(initialValue: MacUnlocker(model: model))
    }

    /// The model may still hold the Mac used before this one.
    private var isCurrent: Bool { model.mac?.id == mac.id }
    private var ready: Bool { isCurrent && model.isConnected }

    private var failure: String? {
        if isCurrent, case .failed(let message) = model.state { message } else { nil }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                // Without a connection there's nothing to open, but another route may help.
                if let failure { failureView(failure) } else { rows }
                if ready, model.reportsLoad {
                    LoadView(monitor: load).background(rowFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                if ready, !model.actions.isEmpty { actions }
                if !isDemo {
                    RoutePicker(mac: mac, select: setRoute)
                }
                Label("End-to-end encrypted, straight to your Mac", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .padding(.top, 34)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topTrailing) { closeButton }
        .presentationDetents([.height(isDemo ? 575 : 790), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground { PanelBackground(kind: mac.kind) }
        .task(id: mac.id) { await model.connect(mac) }
        .task(id: ready) { if ready, !isDemo { await monitor.run(model) } }
        .task(id: ready && model.reportsLoad) { if ready { await load.run(model) } }
    }

    private var header: some View {
        VStack(spacing: 4) {
            MacArt(kind: mac.kind, width: 150).padding(.bottom, 10)
            Text(mac.name).font(.title2.bold()).multilineTextAlignment(.center)
            HStack(spacing: 6) {
                if ready {
                    Circle().fill(.green).frame(width: 7, height: 7)
                    if let path = model.path { Text(path.summary(milliseconds: monitor.milliseconds)).monospacedDigit() } else { Text("Connected") }
                } else if failure != nil {
                    Text("Not connected")
                } else {
                    ProgressView().controlSize(.mini)
                    Text("Connecting…")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if let detail = mac.modelDetail { Text(detail) }
                if mac.health != nil { MacFacts(mac: mac, live: ready) }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            // A locked Mac has nothing to lock.
            if model.isLocked {
                Button { unlocker.start() } label: {
                    if unlocker.busy {
                        actionLabel { ProgressView() }
                    } else {
                        actionLabel { Label("Unlock", systemImage: "lock.open.fill") }
                    }
                }
                .disabled(unlocker.busy)
            }
            ForEach(model.actions.filter { $0 != .lock || !model.isLocked }, id: \.self) { action in
                Button { asked = action } label: { actionLabel { Label(action.title, systemImage: action.symbol) } }
            }
        }
        .buttonStyle(.plain)
        .unlocking(unlocker, macName: mac.name)
        // Here rather than on the panel, so the question points at the buttons.
        .confirming($asked, on: model) { action, _ in acted(action) }
    }

    private func actionLabel(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(rowFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
    }

    private func failureView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Text(message).font(.subheadline).multilineTextAlignment(.center)
            Button("Try Again") { Task { await model.connect(mac) } }.buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var rows: some View {
        VStack(spacing: 0) {
            PanelRow(symbol: "display", color: .blue, title: "Whole Screen", detail: ready ? screenDetail : nil) {
                // One display opens at once; with several the overview shows them first.
                if model.displays.count == 1 { open(.stream(.display(model.displays[0].id))) } else { open(.overview(nil)) }
            }
            Divider().padding(.leading, 62)
            PanelRow(symbol: "macwindow.on.rectangle", color: .indigo, title: "Windows", detail: ready ? model.windows.count.formatted() : nil) {
                open(.overview(nil))
            }
            Divider().padding(.leading, 62)
            PanelRow(symbol: "square.grid.2x2.fill", color: .pink, title: "Apps", detail: nil) {
                open(.overview(.apps))
            }
        }
        .background(rowFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .disabled(!ready)
        .opacity(ready ? 1 : 0.55)
        .animation(.smooth, value: ready)
    }

    private var rowFill: Color {
        .white.opacity(colorScheme == .dark ? 0.08 : 0.75)
    }

    private var screenDetail: String? {
        model.displays.count == 1 ? model.displays[0].name : model.displays.count.formatted()
    }

    @ViewBuilder private var closeButton: some View {
        let label = Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 36, height: 36)
        Button { dismiss() } label: {
            if #available(iOS 26, *) {
                label.glassEffect(.regular.interactive(), in: .circle)
            } else {
                label.background(.thinMaterial, in: Circle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Close"))
        .padding(16)
    }
}

private struct PanelRow: View {
    let symbol: String
    let color: Color
    let title: LocalizedStringKey
    let detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(title).font(.body.weight(.medium))
                Spacer(minLength: 8)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Automatic, the local network or Tailscale. The highlight slides to the chosen one.
private struct RoutePicker: View {
    let mac: PairedMac
    let select: (ConnectionRoute) -> Void
    @Namespace private var highlight
    @Environment(\.colorScheme) private var colorScheme

    private var current: ConnectionRoute { mac.route ?? .automatic }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(ConnectionRoute.allCases, id: \.self) { route in
                row(route)
            }
        }
        .padding(4)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sensoryFeedback(.selection, trigger: current)
    }

    private func row(_ route: ConnectionRoute) -> some View {
        let chosen = route == current
        let available = mac.offers(route)
        return Button { withAnimation(.snappy) { select(route) } } label: {
            HStack(spacing: 12) {
                Image(systemName: route.symbol).foregroundStyle(chosen ? Color.accentColor : .secondary).frame(width: 24)
                Text(route.title).font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                Text(detail(route)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Color.accentColor).opacity(chosen ? 1 : 0)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background {
                if chosen {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(.white.opacity(colorScheme == .dark ? 0.14 : 0.85))
                        .matchedGeometryEffect(id: "chosen", in: highlight)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.5)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func detail(_ route: ConnectionRoute) -> String {
        switch route {
        case .automatic:
            return String(localized: "Local first")
        case .local:
            return mac.addresses.first { $0.kind == .local }?.host ?? ""
        case .tailscale:
            let addresses = mac.addresses.filter(\.kind.isTailscale)
            return (addresses.first { $0.kind == .magicDNS } ?? addresses.first)?.host ?? String(localized: "Not set up")
        }
    }
}

/// Takes its tint from the Mac's picture.
private struct PanelBackground: View {
    let kind: MacKind
    @Environment(\.colorScheme) private var colorScheme

    private var tint: Color {
        switch kind {
        case .laptop: .orange
        case .iMac, .other: .pink
        case .mini, .studio: .cyan
        }
    }

    var body: some View {
        ZStack {
            colorScheme == .dark ? Color(rgb: 0x15161F) : Color(rgb: 0xEDEFFB)
            LinearGradient(colors: [tint.opacity(colorScheme == .dark ? 0.24 : 0.20), .clear], startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
    }
}
