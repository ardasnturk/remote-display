#if os(macOS)
import AppKit
import Testing
@testable import RemoteDisplayClient

@MainActor @Suite struct DockPresenceTests {
    @Test func showsInTheDockWhileAViewerWindowIsOpen() {
        var applied: [NSApplication.ActivationPolicy] = []
        let presence = DockPresence { applied.append($0) }
        presence.opened()
        presence.opened()
        presence.closed()
        #expect(applied == [.regular])
        presence.closed()
        #expect(applied == [.regular, .accessory])
    }

    @Test func ignoresAnExtraClose() {
        var applied: [NSApplication.ActivationPolicy] = []
        let presence = DockPresence { applied.append($0) }
        presence.closed()
        presence.opened()
        presence.closed()
        presence.closed()
        #expect(applied == [.regular, .accessory])
    }
}
#endif
