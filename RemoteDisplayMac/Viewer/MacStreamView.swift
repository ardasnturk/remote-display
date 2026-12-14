import AppKit
import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// Shows one stream of another Mac and sends this Mac's mouse, trackpad and keyboard to it.
final class MacStreamView: NSView {
    private let controller: StreamController
    private let model: DisplayModel
    private var tracking: NSTrackingArea?
    /// What is down on the other Mac, so it is let go when focus leaves or the stream ends.
    private var held = HeldInput()
    /// Where the pointer last was in the picture, for letting go of a button.
    private var lastPoint: (x: Double, y: Double) = (0.5, 0.5)
    private var observers: [NSObjectProtocol] = []

    /// The stream draws the other Mac's cursor, so this Mac's cursor hides over the picture.
    private static let invisibleCursor = NSCursor(image: NSImage(size: NSSize(width: 1, height: 1)), hotSpot: .zero)

    init(controller: StreamController, model: DisplayModel) {
        self.controller = controller
        self.model = model
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(controller.videoLayer)
        controller.infoChanged = { [weak self] in
            guard let self else { return }
            needsLayout = true
            window?.invalidateCursorRects(for: self)
            if controller.acceptsInput, window?.isKeyWindow == true { controller.focusRemote() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { releaseHeld() }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            let center = NotificationCenter.default
            // Typing reaches the window brought to the front here, not the one raised last on the other Mac.
            observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.controller.focusRemote() }
            })
            observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.releaseHeld() }
            })
        }
        window?.makeFirstResponder(self)
        reportSize()
    }

    override func resignFirstResponder() -> Bool {
        releaseHeld()
        return super.resignFirstResponder()
    }

    /// Lets go of every key and button still down on the other Mac.
    private func releaseHeld() {
        let released = held.releaseAll()
        for key in released.keys {
            model.send(.key(KeyInput(keyCode: key, down: false, modifiers: [])))
        }
        guard let id = controller.streamId else { return }
        for button in released.buttons {
            model.send(.pointer(PointerInput(streamId: id, action: .up, button: button, x: lastPoint.x, y: lastPoint.y)))
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        controller.videoLayer.frame = bounds
        CATransaction.commit()
        reportSize()
        window?.invalidateCursorRects(for: self)
    }

    /// A window moved to a screen with another scale needs a stream with another size.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        controller.videoLayer.contentsScale = window?.backingScaleFactor ?? 2
        reportSize()
    }

    private func reportSize() {
        guard window != nil else { return }
        controller.viewSizeChanged(bounds.size, scale: Double(window?.backingScaleFactor ?? 2))
    }

    // MARK: Geometry

    private var videoRect: CGRect {
        guard let info = controller.info else { return bounds }
        return StreamGeometry.fittedRect(videoSize: CGSize(width: info.width, height: info.height), in: bounds)
    }

    /// The width of what is streamed, in the other Mac's points.
    private var macWidth: Double? {
        if let window = controller.window { return window.frame.width }
        if case .display(let id) = controller.target { return model.displays.first { $0.id == id }?.frame.width }
        return nil
    }

    private func location(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    /// Only over a live picture: over the ended or opening overlay this Mac's cursor shows.
    override func resetCursorRects() {
        guard controller.acceptsInput, controller.info != nil else { return }
        addCursorRect(videoRect, cursor: Self.invisibleCursor)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    // MARK: Mouse

    private func pointer(_ event: NSEvent, _ action: PointerInput.Action, _ button: PointerInput.Button) {
        guard let id = controller.streamId else { return }
        let point = location(event)
        // A release outside the picture still lets go, so nothing stays held on the other Mac.
        let position = action == .up ? StreamGeometry.nearest(point, in: videoRect) : StreamGeometry.normalized(point, in: videoRect)
        guard let (x, y) = position else { return }
        lastPoint = (x, y)
        if action == .down { held.button(button, down: true) }
        if action == .up { held.button(button, down: false) }
        let clicks = action == .down || action == .up ? event.clickCount : 1
        model.send(.pointer(PointerInput(streamId: id, action: action, button: button, x: x, y: y,
                                         clickCount: max(1, clicks), modifiers: MacInput.modifiers(event.modifierFlags))))
    }

    override func mouseMoved(with event: NSEvent) { pointer(event, .move, .left) }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        pointer(event, .down, .left)
    }
    override func mouseDragged(with event: NSEvent) { pointer(event, .drag, .left) }
    override func mouseUp(with event: NSEvent) { pointer(event, .up, .left) }
    override func rightMouseDown(with event: NSEvent) { pointer(event, .down, .right) }
    override func rightMouseDragged(with event: NSEvent) { pointer(event, .drag, .right) }
    override func rightMouseUp(with event: NSEvent) { pointer(event, .up, .right) }

    override func scrollWheel(with event: NSEvent) {
        guard let id = controller.streamId else { return }
        let rect = videoRect
        guard let (x, y) = StreamGeometry.normalized(location(event), in: rect) ?? StreamGeometry.normalized(CGPoint(x: rect.midX, y: rect.midY), in: rect) else { return }
        let ratio = StreamGeometry.macPointsPerViewPoint(macWidth: macWidth, videoRect: rect)
        let delta = MacInput.scrollDelta(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas, ratio: ratio)
        model.send(.scroll(ScrollInput(streamId: id, x: x, y: y, dx: delta.dx, dy: delta.dy,
                                       phase: MacInput.phase(event.phase), momentum: MacInput.momentum(event.momentumPhase))))
    }

    // MARK: Keyboard

    /// Without a live stream, keys stay on this Mac: ⌘W closes this window, Return reconnects.
    override func keyDown(with event: NSEvent) {
        guard controller.acceptsInput else { return super.keyDown(with: event) }
        held.key(event.keyCode, down: true)
        model.send(.key(KeyInput(keyCode: event.keyCode, down: true, modifiers: MacInput.modifiers(event.modifierFlags))))
    }

    override func keyUp(with event: NSEvent) {
        // A key pressed while the stream was live is let go even if it has ended since.
        guard held.isHeld(event.keyCode) else { return super.keyUp(with: event) }
        held.key(event.keyCode, down: false)
        model.send(.key(KeyInput(keyCode: event.keyCode, down: false, modifiers: MacInput.modifiers(event.modifierFlags))))
    }

    /// Modifier keys travel as flags on the keys and clicks they change. AppKit sends no key up
    /// for a key held while ⌘ goes down, so held keys are let go then.
    override func flagsChanged(with event: NSEvent) {
        if event.modifierFlags.contains(.command) {
            let released = held.releaseAll()
            for key in released.keys {
                model.send(.key(KeyInput(keyCode: key, down: false, modifiers: [])))
            }
            released.buttons.forEach { held.button($0, down: true) }
        }
    }

    /// ⌘ and ⌃ shortcuts go to the other Mac instead of this Mac's menus. ⌘V sends this
    /// Mac's clipboard first, so it pastes what was copied here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard controller.acceptsInput, window?.firstResponder === self, event.type == .keyDown,
              !event.modifierFlags.intersection([.command, .control]).isEmpty else { return super.performKeyEquivalent(with: event) }
        if event.keyCode == MacKey.v, MacInput.modifiers(event.modifierFlags) == [.command] {
            model.paste()
            return true
        }
        for key in MacInput.keyEquivalent(keyCode: event.keyCode, flags: event.modifierFlags) {
            model.send(.key(key))
        }
        return true
    }
}

struct MacStreamRepresentable: NSViewRepresentable {
    let controller: StreamController
    let model: DisplayModel

    func makeNSView(context: Context) -> MacStreamView {
        MacStreamView(controller: controller, model: model)
    }

    func updateNSView(_ view: MacStreamView, context: Context) {}
}
