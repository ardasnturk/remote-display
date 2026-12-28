import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@MainActor struct UnlockTests {
    private func status(locked: Bool?) -> HostMessage {
        .status(HostStatus(macName: "Fake Mac", version: "0", screenRecording: true, accessibility: true, locked: locked))
    }

    /// Older Mac apps drop the connection on messages they don't know, so they never get a password.
    @Test func anOlderMacIsNeverSentAPassword() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        fake.push(status(locked: nil))
        await settle()
        #expect(!model.isLocked)
        await #expect(throws: (any Error).self) { try await model.unlock(password: "secret") }
        #expect(!fake.messages.contains(.unlock(password: "secret")))
    }

    @Test func aLockedMacIsSentItsPassword() async throws {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        fake.push(status(locked: true))
        await settle()
        #expect(model.isLocked)
        try await model.unlock(password: "secret")
        #expect(fake.messages.contains(.unlock(password: "secret")))
    }
}
