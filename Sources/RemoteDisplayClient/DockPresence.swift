#if os(macOS)
import AppKit

/// A menu bar app that shows in the Dock and ⌘Tab while any of its viewer windows is open.
@MainActor
public final class DockPresence {
    private let apply: (NSApplication.ActivationPolicy) -> Void
    private var open = 0

    public init(apply: @escaping (NSApplication.ActivationPolicy) -> Void) {
        self.apply = apply
    }

    public func opened() {
        open += 1
        if open == 1 { apply(.regular) }
    }

    public func closed() {
        guard open > 0 else { return }
        open -= 1
        if open == 0 { apply(.accessory) }
    }
}
#endif
