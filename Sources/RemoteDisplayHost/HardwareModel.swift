#if os(macOS)
import Foundation
import IOKit

/// What this Mac is, so a device can draw it.
enum HardwareModel {
    /// "MacBook Pro (14-inch, Nov 2024)" on Apple silicon, "MacBookPro16,1" on Intel.
    static let name: String? = productName ?? identifier

    private static var productName: String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        let value = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (value as? Data).flatMap { text(Array($0)) }
    }

    private static var identifier: String? {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return nil }
        return text(bytes)
    }

    /// The C string in `bytes`; nil when it's empty.
    private static func text(_ bytes: [UInt8]) -> String? {
        let text = String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }
}
#endif
