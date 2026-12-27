import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// Where the shelf leads.
enum ShelfDestination: Hashable {
    case overview(OverviewSection?)
    case stream(StreamTarget)
}

/// The app's first screen: every paired Mac as a card. A card grows into that Mac's panel.
struct ShelfView: View {
    @Bindable var model: DisplayModel
    let macs: [PairedMac]
    @Binding var path: [ShelfDestination]
    @Binding var selected: PairedMac?
    var pairing: Bool
    var openInNewWindow: ((StreamTarget) -> Void)?
    var add: () -> Void
    var settings: () -> Void
    var setRoute: (ConnectionRoute, PairedMac) -> Void
    var forget: (PairedMac) -> Void
    @Namespace private var cards
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 16)], alignment: .leading, spacing: 16) {
                    ForEach(macs) { mac in
                        MacCard(mac: mac, connected: model.isConnected && model.mac?.id == mac.id, isDemo: isDemo(mac),
                                open: { selected = mac }, forget: { forget(mac) })
                            .matchedTransitionSource(id: mac.id, in: cards)
                    }
                }
                .padding()
            }
            .background(WaveBackground())
            .navigationTitle(Text("My Macs"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape", action: settings)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if pairing {
                        ProgressView()
                    } else {
                        Button("Pair Another Mac…", systemImage: "plus", action: add)
                    }
                }
            }
            .navigationDestination(for: ShelfDestination.self) { destination in
                switch destination {
                case .overview(let section):
                    DisplayContentView(model: model, startAt: section, open: { path.append(.stream($0)) }, openInNewWindow: openInNewWindow)
                        .background(WaveBackground())
                case .stream(let target):
                    StreamScreen(model: model, target: target)
                }
            }
        }
        .sheet(item: $selected) { chosen in
            // The list has the newest route and model.
            let mac = macs.first { $0.id == chosen.id } ?? chosen
            MacPanel(model: model, mac: mac, isDemo: isDemo(mac), setRoute: { setRoute($0, mac) }) { destination in
                selected = nil
                path = [destination]
            }
            .navigationTransition(.zoom(sourceID: chosen.id, in: cards))
        }
        .onChange(of: scenePhase) { _, phase in
            // On the shelf itself nothing needs the Mac.
            if phase == .active, selected != nil || !path.isEmpty { Task { await model.reconnect() } }
        }
    }

    private func isDemo(_ mac: PairedMac) -> Bool { model.isDemo && model.mac?.id == mac.id }
}

private struct MacCard: View {
    let mac: PairedMac
    let connected: Bool
    let isDemo: Bool
    let open: () -> Void
    let forget: () -> Void
    @State private var asksToForget = false

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 14) {
                MacArt(kind: mac.kind, width: 112)
                    .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mac.name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    HStack(spacing: 5) {
                        if connected {
                            Circle().fill(.green).frame(width: 7, height: 7)
                            Text("Connected")
                        } else if isDemo {
                            Text("Demo")
                        } else {
                            Image(systemName: (mac.route ?? .automatic).symbol)
                            Text((mac.route ?? .automatic).summary)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                .padding(.trailing, 28)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard()
        .overlay(alignment: .bottomTrailing) {
            Menu {
                if isDemo {
                    Button("Leave the Demo", systemImage: "xmark.circle", action: forget)
                } else {
                    Button("Forget This Mac…", systemImage: "trash", role: .destructive) { asksToForget = true }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("More"))
            .padding(.trailing, 4)
            .padding(.bottom, 10)
        }
        .confirmationDialog(Text("Forget \(mac.name)?"), isPresented: $asksToForget, titleVisibility: .visible) {
            Button("Forget This Mac", role: .destructive, action: forget)
        } message: {
            Text("To use it again, scan a new pairing code on the Mac.")
        }
    }
}

extension ConnectionRoute {
    var symbol: String {
        switch self {
        case .automatic: "arrow.triangle.branch"
        case .local: "wifi"
        case .tailscale: "point.3.connected.trianglepath.dotted"
        }
    }

    var title: String {
        switch self {
        case .automatic: String(localized: "Automatic")
        case .local: String(localized: "Local Network")
        case .tailscale: "Tailscale"
        }
    }

    /// For the card, where "Automatic" alone wouldn't say much.
    var summary: String {
        self == .automatic ? String(localized: "Local first") : title
    }
}
