#if canImport(UIKit)
import UIKit

/// A picture from the Mac: a window thumbnail or an app icon.
public typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit

/// A picture from the Mac: a window thumbnail or an app icon.
public typealias PlatformImage = NSImage
#endif

/// This device's clipboard, as plain text.
public enum SystemClipboard {
    @MainActor public static var string: String? {
        get {
            #if canImport(UIKit)
            UIPasteboard.general.string
            #else
            NSPasteboard.general.string(forType: .string)
            #endif
        }
        set {
            #if canImport(UIKit)
            UIPasteboard.general.string = newValue
            #else
            NSPasteboard.general.clearContents()
            if let newValue { NSPasteboard.general.setString(newValue, forType: .string) }
            #endif
        }
    }
}
