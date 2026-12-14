#if os(macOS)
import AppKit
import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@Suite struct MacInputTests {
    @Test func mapsModifierFlags() {
        #expect(MacInput.modifiers([.command, .shift]) == [.command, .shift])
        #expect(MacInput.modifiers([.option, .control, .function, .capsLock]) == [.option, .control, .function, .capsLock])
    }

    @Test func mapsScrollPhases() {
        #expect(MacInput.phase(.began) == .began)
        #expect(MacInput.phase(.stationary) == .changed)
        #expect(MacInput.phase([]) == .none)
        #expect(MacInput.phase(.cancelled) == .cancelled)
        #expect(MacInput.momentum(.ended) == .ended)
        #expect(MacInput.momentum([]) == .none)
    }

    /// Positive scrollingDeltaY is content moving down, the same sign the protocol uses.
    @Test func scalesTrackpadDeltasAndWheelLines() {
        #expect(MacInput.scrollDelta(dx: 0, dy: 3, precise: true, ratio: 2) == (0, 6))
        #expect(MacInput.scrollDelta(dx: 0, dy: -1, precise: false, ratio: 2) == (0, -10))
    }

    /// AppKit sends no keyUp for ⌘ shortcuts, so both go out together.
    @Test func sendsKeyEquivalentsAsDownAndUp() {
        let pair = MacInput.keyEquivalent(keyCode: MacKey.c, flags: .command)
        #expect(pair == [KeyInput(keyCode: MacKey.c, down: true, modifiers: .command),
                         KeyInput(keyCode: MacKey.c, down: false, modifiers: .command)])
    }
}
#endif
