#if os(macOS)
import CoreGraphics
import Foundation
import IOKit.pwr_mgt
import RemoteDisplayKit

/// The Mac's lock screen, and the few things done to it. Tests put their own in its place.
struct ScreenLock: Sendable {
    var isLocked: @Sendable () -> Bool
    var wakeDisplay: @Sendable () -> Void
    var press: @Sendable (KeyInput) -> Void
    var type: @Sendable (String) -> Void
    /// How long the lock screen gets to appear, and to check the password.
    var settle: Duration = .seconds(1)
    var patience: Duration = .seconds(5)

    static let system = ScreenLock(
        isLocked: {
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        },
        wakeDisplay: {
            var id = IOPMAssertionID(0)
            IOPMAssertionDeclareUserActivity("Remote Display unlocks the screen" as CFString, kIOPMUserActiveLocal, &id)
        },
        press: { InputInjector.key($0) },
        type: { InputInjector.type($0) }
    )

    /// Types `password` at the lock screen and waits for it to open.
    ///
    /// The password must never land anywhere else, so every step first checks that the Mac is
    /// still locked: someone may unlock it by hand or with a watch meanwhile. It is typed once,
    /// and never kept.
    func unlock(password: String) async throws {
        guard !password.isEmpty else { throw DisplayError(.unlockFailed, "The password is empty.") }
        guard isLocked() else { return }
        wakeDisplay()
        try await Task.sleep(for: settle)
        // Whatever was typed there before goes first.
        guard isLocked() else { return }
        stroke(MacKey.a, .command)
        stroke(MacKey.delete)
        for character in password {
            guard isLocked() else { return }
            type(String(character))
            try await Task.sleep(for: .milliseconds(12))
        }
        guard isLocked() else { return }
        stroke(MacKey.return)
        let end = ContinuousClock.now + patience
        while ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(100))
            if !isLocked() { return }
        }
        throw DisplayError(.unlockFailed, "The Mac is still locked. Check the password.")
    }

    private func stroke(_ key: UInt16, _ modifiers: Modifiers = []) {
        press(KeyInput(keyCode: key, down: true, modifiers: modifiers))
        press(KeyInput(keyCode: key, down: false, modifiers: modifiers))
    }
}
#endif
