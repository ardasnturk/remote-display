import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// One paired Mac on the shelf: its picture, whether it can be reached, and what it last said about itself.
struct MacCard: View {
    let mac: PairedMac
    let connected: Bool
    let isDemo: Bool
    /// Nil until the first check is done.
    let presence: MacPresence.State?
    let open: () -> Void
    let forget: () -> Void
    @State private var asksToForget = false

    private var away: Bool { !connected && !isDemo && presence == .offline }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                statusLine
                MacArt(kind: mac.kind, width: 112)
                    .frame(maxWidth: .infinity)
                    .saturation(away ? 0.2 : 1)
                    .opacity(away ? 0.55 : 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mac.name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Group {
                        // Always there, so cards in a row are the same height.
                        Text(mac.modelDetail ?? " ").lineLimit(1)
                        HStack(spacing: 0) {
                            Image(systemName: "battery.100percent").hidden().frame(width: 0)
                            MacFacts(mac: mac, live: connected || isDemo)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            // Text that may shrink would rather do so than let the card be a point taller.
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard()
        .overlay(alignment: .topTrailing) { menu }
        .animation(.smooth, value: presence)
        .confirmationDialog(Text("Forget \(mac.name)?"), isPresented: $asksToForget, titleVisibility: .visible) {
            Button("Forget This Mac", role: .destructive, action: forget)
        } message: {
            Text("To use it again, scan a new pairing code on the Mac.")
        }
    }

    private var statusLine: some View {
        HStack(spacing: 5) {
            if connected {
                dot(.green)
                Text("Connected")
            } else if isDemo {
                Text("Demo")
            } else if case .online(let reach) = presence {
                dot(.green)
                Text(reach.path.summary(milliseconds: reach.milliseconds))
            } else if away {
                dot(.gray)
                if let seen = mac.lastSeen {
                    Text("Last seen \(seen.formatted(.relative(presentation: .named)))")
                } else {
                    Text("Not reachable")
                }
            } else {
                Image(systemName: (mac.route ?? .automatic).symbol)
                Text((mac.route ?? .automatic).summary)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.trailing, 26)
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 7, height: 7)
    }

    private var menu: some View {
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
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(Text("More"))
        .padding(.trailing, 2)
        .padding(.top, 1)
    }
}

/// Battery and free disk space.
struct MacFacts: View {
    let mac: PairedMac
    /// The Mac is connected, so what it said still holds.
    let live: Bool

    /// A battery level says nothing an hour later; disk space still does.
    private var battery: Int? {
        guard live || (mac.healthDate.map { Date().timeIntervalSince($0) < 3600 } ?? false) else { return nil }
        return mac.health?.battery
    }

    var body: some View {
        HStack(spacing: 8) {
            if let battery {
                HStack(spacing: 3) {
                    Image(systemName: symbol(battery)).foregroundStyle(battery <= 20 && mac.health?.onPower != true ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    Text((Double(battery) / 100).formatted(.percent.precision(.fractionLength(0))))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Battery: \((Double(battery) / 100).formatted(.percent.precision(.fractionLength(0))))"))
            }
            if let disk = mac.health?.freeDisk {
                Text("\(disk.formatted(.byteCount(style: .file))) free")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func symbol(_ level: Int) -> String {
        if mac.health?.onPower == true { return "battery.100percent.bolt" }
        return switch level {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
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

extension PairedMac {
    /// A route chosen earlier can always be left, but one without an address can't be chosen.
    func offers(_ route: ConnectionRoute) -> Bool {
        route != .tailscale || addresses.contains { $0.kind.isTailscale }
    }
}
