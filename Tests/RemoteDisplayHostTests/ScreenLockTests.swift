import Synchronization
import Testing
import RemoteDisplayKit
@testable import RemoteDisplayHost

/// A lock screen in memory: takes what is typed and opens for the right password.
private final class FakeLock: Sendable {
    struct State { var locked = true; var field = ""; var typed = ""; var opensAfter: Int?; var strokes = 0 }
    let state = Mutex(State())
    let password: String

    init(password: String, locked: Bool = true, opensAfter: Int? = nil) {
        self.password = password
        state.withLock { $0.locked = locked; $0.opensAfter = opensAfter; $0.field = "left over" }
    }

    var screen: ScreenLock {
        ScreenLock(
            isLocked: { self.state.withLock { $0.locked } },
            wakeDisplay: {},
            press: { key in
                self.state.withLock {
                    guard key.down else { return }
                    $0.strokes += 1
                    if key.keyCode == MacKey.delete { $0.field = "" }
                    if key.keyCode == MacKey.return, $0.field == self.password { $0.locked = false }
                }
            },
            type: { text in
                self.state.withLock {
                    $0.typed += text
                    $0.field += text
                    if let count = $0.opensAfter, $0.typed.count >= count { $0.locked = false }
                }
            },
            settle: .zero, patience: .milliseconds(300)
        )
    }
}

struct ScreenLockTests {
    @Test func theRightPasswordOpensIt() async throws {
        let lock = FakeLock(password: "pässword 1")
        try await lock.screen.unlock(password: "pässword 1")
        #expect(!lock.screen.isLocked())
    }

    @Test func aWrongPasswordIsTypedOnceAndReported() async {
        let lock = FakeLock(password: "right")
        await #expect(throws: DisplayError.self) { try await lock.screen.unlock(password: "wrong") }
        #expect(lock.state.withLock { $0.typed } == "wrong")
    }

    /// A password must not end up in whatever app is in front.
    @Test func nothingIsTypedOnAnUnlockedMac() async throws {
        let lock = FakeLock(password: "secret", locked: false)
        try await lock.screen.unlock(password: "secret")
        #expect(lock.state.withLock { $0.typed.isEmpty && $0.strokes == 0 })
    }

    @Test func typingStopsWhenSomeoneElseUnlocksIt() async throws {
        let lock = FakeLock(password: "secret", opensAfter: 2)
        try await lock.screen.unlock(password: "secret")
        #expect(lock.state.withLock { $0.typed } == "se")
        // Select all and delete only: no Return for the app in front.
        #expect(lock.state.withLock { $0.strokes } == 2)
    }

    @Test func staysAwakeOnlyWithAReason() {
        #expect(!Wakefulness(always: false, onPower: true, connected: false, streaming: false).system)
        #expect(Wakefulness(always: true, onPower: true, connected: false, streaming: false).system)
        // The choice doesn't empty a battery, but a connected device does keep the Mac awake.
        #expect(!Wakefulness(always: true, onPower: false, connected: false, streaming: false).system)
        #expect(Wakefulness(always: false, onPower: false, connected: true, streaming: false).system)
        #expect(!Wakefulness(always: true, onPower: true, connected: true, streaming: false).display)
        #expect(Wakefulness(always: false, onPower: false, connected: true, streaming: true).display)
    }
}
