#if os(macOS)
import AppKit
import ApplicationServices
import CoreGraphics
import RemoteDisplayKit

/// Posts mouse, scroll and keyboard events as if they came from the Mac's own devices.
/// Needs Accessibility.
enum InputInjector {
    nonisolated(unsafe) private static let source = CGEventSource(stateID: .hidSystemState)

    static func flags(_ modifiers: Modifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.function) { flags.insert(.maskSecondaryFn) }
        if modifiers.contains(.capsLock) { flags.insert(.maskAlphaShift) }
        return flags
    }

    static func pointer(_ input: PointerInput, at point: CGPoint) {
        let type: CGEventType
        let button: CGMouseButton = input.button == .right ? .right : .left
        switch (input.action, input.button) {
        case (.move, _): type = .mouseMoved
        case (.down, .left): type = .leftMouseDown
        case (.down, .right): type = .rightMouseDown
        case (.up, .left): type = .leftMouseUp
        case (.up, .right): type = .rightMouseUp
        case (.drag, .left): type = .leftMouseDragged
        case (.drag, .right): type = .rightMouseDragged
        }
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: button) else { return }
        if input.action == .down || input.action == .up {
            event.setIntegerValueField(.mouseEventClickState, value: Int64(max(1, input.clickCount)))
        }
        event.flags = flags(input.modifiers)
        event.post(tap: .cghidEventTap)
    }

    static func scroll(_ input: ScrollInput, at point: CGPoint, lines: (Int32, Int32)) {
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: lines.0, wheel2: lines.1, wheel3: 0) else { return }
        event.location = point
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: input.dy)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: input.dx)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: input.dy)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: input.dx)
        let phase: Int64 = switch input.phase {
        case .none: 0
        case .began: 1
        case .changed: 2
        case .ended: 4
        case .cancelled: 8
        }
        let momentum: Int64 = switch input.momentum {
        case .none: 0
        case .began: 1
        case .changed: 2
        case .ended: 3
        }
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        event.post(tap: .cghidEventTap)
    }

    static func key(_ input: KeyInput) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: input.keyCode, keyDown: input.down) else { return }
        var flags = flags(input.modifiers)
        // A Mac keyboard marks these keys with Fn (and the arrows as keypad keys). The system
        // shortcuts on them, such as ⌃← and ⌃→ for Spaces, only answer with those flags set.
        if arrowKeys.contains(input.keyCode) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
        if functionKeys.contains(input.keyCode) { flags.insert(.maskSecondaryFn) }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    private static let arrowKeys: Set<UInt16> = [MacKey.left, MacKey.right, MacKey.down, MacKey.up]
    private static let functionKeys: Set<UInt16> = [MacKey.home, MacKey.end, MacKey.pageUp, MacKey.pageDown, MacKey.forwardDelete]

    /// Types text as Unicode, whatever keyboard layout the Mac uses.
    static func type(_ text: String) {
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            let chunk = Array(units[index..<min(index + 16, units.count)])
            index += chunk.count
            for down in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                event.post(tap: .cghidEventTap)
            }
        }
    }
}

/// Raises, resizes and finds windows through Accessibility.
enum WindowControl {
    /// The Accessibility element of a window, matched by its frame, then its title.
    static func element(for window: MacWindow) -> AXUIElement? {
        let app = AXUIElementCreateApplication(window.pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return nil }
        let target = window.frame.cgRect
        func score(_ element: AXUIElement) -> Double {
            guard let frame = frame(of: element) else { return .infinity }
            var distance = abs(frame.minX - target.minX) + abs(frame.minY - target.minY) + abs(frame.width - target.width) + abs(frame.height - target.height)
            if title(of: element) != window.title { distance += 10_000 }
            return distance
        }
        return windows.min { score($0) < score($1) }
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        // swiftlint:disable force_cast
        AXValueGetValue(position as! AXValue, .cgPoint, &origin)
        AXValueGetValue(size as! AXValue, .cgSize, &extent)
        // swiftlint:enable force_cast
        return CGRect(origin: origin, size: extent)
    }

    static func title(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &value)
        return value as? String
    }

    static func raise(_ window: MacWindow) {
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        guard let element = element(for: window) else { return }
        var minimized: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimized) == .success, (minimized as? Bool) == true {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
    }

    /// Resizes the window to `size` points, kept inside the visible part of its screen.
    @discardableResult
    static func resize(_ window: MacWindow, to size: CGSize) -> Bool {
        guard let element = element(for: window), let current = frame(of: element) else { return false }
        let visible = visibleFrame(containing: current)
        var target = CGSize(width: min(size.width, visible.width), height: min(size.height, visible.height))
        // Keep the shape when the screen is smaller than the view.
        let aspect = size.width / max(size.height, 1)
        if target.width / max(target.height, 1) > aspect {
            target.width = target.height * aspect
        } else {
            target.height = target.width / aspect
        }
        var origin = current.origin
        origin.x = min(max(origin.x, visible.minX), visible.maxX - target.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - target.height)
        var point = origin
        var extent = target
        if let position = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        }
        guard let value = AXValueCreate(.cgSize, &extent) else { return false }
        return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value) == .success
    }

    /// Moves and sizes the window to `frame` (top-left global points), e.g. back where it was.
    @discardableResult
    static func setFrame(_ window: MacWindow, to frame: CGRect) -> Bool {
        guard let element = element(for: window) else { return false }
        var point = frame.origin
        var extent = frame.size
        guard let size = AXValueCreate(.cgSize, &extent), let position = AXValueCreate(.cgPoint, &point) else { return false }
        AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, size)
        return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position) == .success
    }

    /// The visible frame (without menu bar and Dock) of the screen holding `rect`, in top-left global points.
    static func visibleFrame(containing rect: CGRect) -> CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let screens = NSScreen.screens.map { screen -> CGRect in
            let frame = screen.visibleFrame
            return CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
        }
        return screens.max { $0.intersection(rect).area < $1.intersection(rect).area } ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    /// Backing scale of the screen holding `rect`.
    static func scale(containing rect: CGRect) -> Double {
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let screen = NSScreen.screens.max { a, b in
            let fa = CGRect(x: a.frame.minX, y: mainHeight - a.frame.maxY, width: a.frame.width, height: a.frame.height)
            let fb = CGRect(x: b.frame.minX, y: mainHeight - b.frame.maxY, width: b.frame.width, height: b.frame.height)
            return fa.intersection(rect).area < fb.intersection(rect).area
        }
        return Double(screen?.backingScaleFactor ?? 2)
    }

    /// The current frame of a window by its number, or nil once it's gone.
    static func currentFrame(windowId: UInt32) -> (frame: CGRect, onScreen: Bool)? {
        guard let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(windowId)) as? [[String: Any]],
              let first = info.first, let bounds = first[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return (rect, (first[kCGWindowIsOnscreen as String] as? Bool) ?? false)
    }
}

extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

public enum Permissions {
    public static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }
    public static var accessibility: Bool { AXIsProcessTrusted() }

    public static func requestScreenRecording() {
        CGRequestScreenCaptureAccess()
    }

    public static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    public static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
#endif
