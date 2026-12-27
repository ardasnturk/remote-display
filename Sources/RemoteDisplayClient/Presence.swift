import Foundation
import Observation
import RemoteDisplayKit

/// Which paired Macs can be reached right now, for the shelf.
@MainActor @Observable
public final class MacPresence {
    public enum State: Sendable, Hashable {
        case online(Reach)
        case offline
    }

    /// Missing until a Mac's first check is done.
    public private(set) var states: [String: State] = [:]
    /// When a Mac last answered since the app started.
    public private(set) var lastSeen: [String: Date] = [:]
    @ObservationIgnored private let probe: @Sendable (PairedMac) async -> Reach?
    /// Macs put to sleep from here. A check could wake them, so they are left alone for a while.
    @ObservationIgnored private var asleep: [String: Date] = [:]
    /// Keeps when each Mac last answered.
    @ObservationIgnored private let store: PairingStore?

    public init(store: PairingStore? = nil, probe: @escaping @Sendable (PairedMac) async -> Reach? = { await DisplayClient.probe($0) }) {
        self.store = store
        self.probe = probe
    }

    /// Checks now and once a minute, until the task calling it is cancelled.
    public func watch(_ macs: [PairedMac]) async {
        while !Task.isCancelled {
            await check(macs)
            try? await Task.sleep(for: .seconds(60))
        }
    }

    public func check(_ macs: [PairedMac]) async {
        await withTaskGroup(of: (String, Reach?).self) { group in
            for mac in macs where !isAsleep(mac.id) {
                group.addTask { [probe] in (mac.id, await probe(mac)) }
            }
            for await (id, reach) in group {
                // A cancelled check finds nothing, which says nothing about the Mac.
                guard !Task.isCancelled, !isAsleep(id) else { continue }
                if let reach {
                    states[id] = .online(reach)
                    saw(id)
                } else {
                    states[id] = .offline
                }
            }
        }
    }

    public func fellAsleep(_ id: String) {
        asleep[id] = Date()
        states[id] = .offline
        saw(id)
    }

    private func isAsleep(_ id: String) -> Bool {
        asleep[id].map { Date().timeIntervalSince($0) < 300 } ?? false
    }

    private func saw(_ id: String) {
        lastSeen[id] = Date()
        guard let store, var mac = store.mac(id) else { return }
        mac.lastSeen = Date()
        store.update(mac)
    }
}
