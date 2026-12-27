import Foundation
import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@MainActor @Suite(.serialized) struct PresenceTests {
    private func mac(_ id: String) -> PairedMac {
        PairedMac(id: id, name: id, publicKey: Data(count: 32), addresses: [], port: 1)
    }

    @Test func tellsReachableMacsFromOthers() async {
        let reach = Reach(path: .tailscale, milliseconds: 21)
        let presence = MacPresence { $0.id == "on" ? reach : nil }
        #expect(presence.states.isEmpty)
        await presence.check([mac("on"), mac("off")])
        #expect(presence.states == ["on": .online(reach), "off": .offline])
        #expect(presence.lastSeen["on"] != nil)
        #expect(presence.lastSeen["off"] == nil)
    }

    /// Checking a Mac that was just put to sleep could wake it.
    @Test func leavesASleepingMacAlone() async {
        let presence = MacPresence { _ in Reach(path: .local, milliseconds: 1) }
        presence.fellAsleep("a")
        await presence.check([mac("a")])
        #expect(presence.states["a"] == .offline)
    }

    @Test func sleepIsSentOnlyToAMacThatTakesIt() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        #expect(await model.perform(.sleep) == false)
        #expect(!fake.messages.contains(.system(.sleep)))
        fake.push(.status(HostStatus(macName: "Fake Mac", version: "1", screenRecording: true, accessibility: true,
                                     health: MacHealth(battery: 50), actions: ["sleep", "dance"])))
        await settle()
        #expect(model.actions == [.sleep])
        #expect(model.store.mac("fake")?.health?.battery == 50)
        #expect(await model.perform(.sleep))
        #expect(fake.messages.contains(.system(.sleep)))
        #expect(!model.isConnected)
    }
}
