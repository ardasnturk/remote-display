import Foundation
import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@MainActor @Suite(.serialized) struct ConnectionChoiceTests {
    private func emptyModel() -> DisplayModel {
        DisplayModel(store: PairingStore(defaultsKey: "test.\(UUID())", keychainService: "test"), device: DeviceInfo(name: "Test", platform: "iOS", appVersion: "0"))
    }

    /// Choosing a second Mac while the first still connects: the first one's late answer is dropped.
    @Test func aLateAnswerDoesNotReplaceTheLaterChoice() async {
        let model = emptyModel()
        let slow = FakeConnection(id: "slow"), quick = FakeConnection(id: "quick")
        let first = Task { await model.run { await settle(150); return slow } }
        await settle(30)
        await model.run { quick }
        await first.value
        #expect(model.mac?.id == "quick")
        #expect(model.isConnected)
        #expect(slow.isClosed)
        #expect(model.store.mac("slow") == nil)
    }

    @Test func aLateFailureDoesNotReplaceTheLaterChoice() async {
        let model = emptyModel()
        let first = Task { await model.run { await settle(150); throw TransportError.closed } }
        await settle(30)
        await model.run { FakeConnection() }
        await first.value
        #expect(model.state == .connected)
    }

    @Test func theMacsModelIsRemembered() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        fake.push(.status(HostStatus(macName: "Fake Mac", version: "0", screenRecording: true, accessibility: true, model: "Mac mini (2024)")))
        await settle()
        #expect(model.mac?.kind == .mini)
        #expect(model.store.mac("fake")?.model == "Mac mini (2024)")
    }

    /// The route of a Mac that isn't in use is saved without connecting or reordering the list.
    @Test func theRouteIsRememberedPerMac() async throws {
        let model = emptyModel()
        for id in ["a", "b"] {
            model.store.save(PairedMac(id: id, name: id, publicKey: Data(count: 32), addresses: [], port: 1))
        }
        await model.setRoute(.local, for: try #require(model.store.mac("a")))
        #expect(model.store.macs().map(\.id) == ["b", "a"])
        #expect(model.store.mac("a")?.route == .local)
        #expect(model.store.mac("b")?.route == nil)
        #expect(model.state == .idle)
    }
}
