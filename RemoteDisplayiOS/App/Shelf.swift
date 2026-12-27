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
    let presence: MacPresence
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
                                presence: presence.states[mac.id], open: { selected = mac }, forget: { forget(mac) })
                            .matchedTransitionSource(id: mac.id, in: cards)
                    }
                }
                .padding()
            }
            .refreshable { await presence.check(realMacs) }
            // Again when a Mac or its route changes, and when the app comes back.
            .task(id: Watch(macs: realMacs.map { "\($0.id) \($0.route?.rawValue ?? "")" }, active: scenePhase == .active)) {
                if scenePhase == .active { await presence.watch(realMacs) }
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
            MacPanel(model: model, mac: mac, isDemo: isDemo(mac), setRoute: { setRoute($0, mac) }, acted: { action in
                if action == .sleep { presence.fellAsleep(mac.id) }
                selected = nil
            }) { destination in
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

    private struct Watch: Equatable {
        var macs: [String]
        var active: Bool
    }

    private var realMacs: [PairedMac] { macs.filter { !isDemo($0) } }

    private func isDemo(_ mac: PairedMac) -> Bool { model.isDemo && model.mac?.id == mac.id }
}
