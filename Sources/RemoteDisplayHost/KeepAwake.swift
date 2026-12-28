#if os(macOS)
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// Why the Mac shouldn't fall asleep on its own. Sleep chosen by a person, and closing the lid, still work.
struct Wakefulness: Equatable, Sendable {
    /// The Mac keeps running, so devices can reach it.
    var system: Bool
    /// The screen stays on, as while watching a video.
    var display: Bool

    /// `always` is the person's choice, and holds only on mains power so it can't empty a battery.
    init(always: Bool, onPower: Bool, connected: Bool, streaming: Bool) {
        system = connected || (always && onPower)
        display = streaming
    }
}

/// Holds the power assertions behind `Wakefulness`. macOS drops them when the app quits.
@MainActor final class KeepAwake {
    private var held: [String: IOPMAssertionID] = [:]

    func apply(_ wanted: Wakefulness) {
        set(kIOPMAssertPreventUserIdleSystemSleep, wanted.system)
        set(kIOPMAssertPreventUserIdleDisplaySleep, wanted.display)
    }

    private func set(_ type: String, _ on: Bool) {
        if on, held[type] == nil {
            var id = IOPMAssertionID(0)
            let reason = "Remote Display is in use" as CFString
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &id) == kIOReturnSuccess { held[type] = id }
        } else if !on, let id = held.removeValue(forKey: type) {
            IOPMAssertionRelease(id)
        }
    }

    /// A Mac without a battery is always on mains power.
    static var onPower: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return type != kIOPMBatteryPowerKey
    }
}
#endif
