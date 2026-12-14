import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@Suite struct HeldInputTests {
    /// Keys and buttons still down when focus leaves are let go once, and only those.
    @Test func releasingLetsGoOfWhatIsHeld() {
        var held = HeldInput()
        held.key(0x00, down: true)
        held.key(0x01, down: true)
        held.key(0x01, down: false)
        held.button(.left, down: true)
        let released = held.releaseAll()
        #expect(released.keys == [0x00])
        #expect(released.buttons == [.left])
        #expect(held.releaseAll().keys.isEmpty)
        #expect(held.releaseAll().buttons.isEmpty)
    }

    /// A key up for a key this Mac never sent down still goes through only when held.
    @Test func knowsWhatIsHeld() {
        var held = HeldInput()
        #expect(!held.isHeld(0x24))
        held.key(0x24, down: true)
        #expect(held.isHeld(0x24))
    }
}
