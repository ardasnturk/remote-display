import AppKit
import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// Shows one stream of another Mac and sends this Mac's mouse, trackpad and keyboard to it.
final class MacStreamView: NSView {
    private let controller: StreamController
    private let model: DisplayModel
    private var tracking: NSTrackingArea?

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
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        reportSize()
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

    override func resetCursorRects() {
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

    override func keyDown(with event: NSEvent) {
        model.send(.key(KeyInput(keyCode: event.keyCode, down: true, modifiers: MacInput.modifiers(event.modifierFlags))))
    }

    override func keyUp(with event: NSEvent) {
        model.send(.key(KeyInput(keyCode: event.keyCode, down: false, modifiers: MacInput.modifiers(event.modifierFlags))))
    }

    /// Modifier keys travel as flags on the keys and clicks they change.
    override func flagsChanged(with event: NSEvent) {}

    /// ⌘ and ⌃ shortcuts go to the other Mac instead of this Mac's menus. ⌘V sends this
    /// Mac's clipboard first, so it pastes what was copied here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown,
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
