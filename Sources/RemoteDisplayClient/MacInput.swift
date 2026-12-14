#if os(macOS)
import AppKit
import RemoteDisplayKit

/// AppKit's mouse, trackpad and keyboard events in Remote Display's terms.
public enum MacInput {
    /// Points one notch of a mouse wheel scrolls.
    public static let wheelLinePoints = 10.0

    public static func modifiers(_ flags: NSEvent.ModifierFlags) -> Modifiers {
        var modifiers: Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.function) { modifiers.insert(.function) }
        if flags.contains(.capsLock) { modifiers.insert(.capsLock) }
        return modifiers
    }

    public static func phase(_ phase: NSEvent.Phase) -> ScrollInput.Phase {
        if phase.contains(.began) { return .began }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.cancelled) { return .cancelled }
        if phase.contains(.changed) || phase.contains(.stationary) { return .changed }
        return .none
    }

    public static func momentum(_ phase: NSEvent.Phase) -> ScrollInput.Momentum {
        if phase.contains(.began) { return .began }
        if phase.contains(.ended) || phase.contains(.cancelled) { return .ended }
        if phase.contains(.changed) || phase.contains(.stationary) { return .changed }
        return .none
    }

    /// Trackpad deltas are view points, scaled to Mac points; wheel deltas are lines.
    /// Both keep AppKit's sign: positive `dy` is content moving down, as the protocol wants.
    public static func scrollDelta(dx: Double, dy: Double, precise: Bool, ratio: Double) -> (dx: Double, dy: Double) {
        precise ? (dx * ratio, dy * ratio) : (dx * wheelLinePoints, dy * wheelLinePoints)
    }

    /// A ⌘ shortcut as a press and a release: AppKit sends no keyUp for them.
    public static func keyEquivalent(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> [KeyInput] {
        let modifiers = modifiers(flags)
        return [KeyInput(keyCode: keyCode, down: true, modifiers: modifiers), KeyInput(keyCode: keyCode, down: false, modifiers: modifiers)]
    }
}
#endif
