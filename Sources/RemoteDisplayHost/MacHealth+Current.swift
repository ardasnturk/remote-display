#if os(macOS)
import Carbon.HIToolbox
import Foundation
import IOKit.ps
import RemoteDisplayKit

extension MacHealth {
    static func current() -> MacHealth {
        var health = MacHealth(freeDisk: freeDisk)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return health }
        for source in sources {
            // A UPS or a mouse is a power source too.
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = description[kIOPSCurrentCapacityKey] as? Int,
                  let full = description[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            health.battery = min(100, max(0, level * 100 / full))
            health.onPower = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        }
        return health
    }

    private static var freeDisk: Int64? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let bytes = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
              bytes > 0 else { return nil }
        return bytes / 1_000_000_000 * 1_000_000_000
    }
}

extension SystemAction {
    /// Does it a moment later, so the answer still reaches the device.
    @MainActor func perform() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            switch self {
            case .lock:
                // Lock Screen in the Apple menu: ⌃⌘Q.
                for down in [true, false] {
                    InputInjector.key(KeyInput(keyCode: Self.keyCodeOfQ, down: down, modifiers: [.control, .command]))
                }
            case .sleep:
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
                task.arguments = ["sleepnow"]
                try? task.run()
            }
        }
    }

    /// Shortcuts go by the letter, and Q isn't in the same place on every keyboard.
    @MainActor private static var keyCodeOfQ: UInt16 {
        let usual = UInt16(kVK_ANSI_Q)
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return usual }
        let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return layout.withUnsafeBytes { bytes in
            guard let keyboard = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return usual }
            return (0..<UInt16(50)).first { code in
                var dead: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(keyboard, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                               OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &characters)
                return length == 1 && characters[0] == UniChar(UInt8(ascii: "q"))
            } ?? usual
        }
    }
}
#endif
