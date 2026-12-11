#if os(iOS)
import AVFoundation
import SwiftUI
import UIKit
import RemoteDisplayKit

/// The picture of a Mac window, and every way of using it: touch, trackpad, mouse and keyboard.
///
/// * Tap: click (a quick second tap is a double click). Two-finger tap or secondary click: right click.
/// * One or two fingers: scroll, with momentum. Trackpad and mouse wheel: scroll.
/// * Long press, then move: drag. With a pointer: press and move to drag, hover to move.
/// * Hardware keyboard: every key and shortcut. Software keyboard: text.
final class StreamUIView: UIView, UIKeyInput, UIGestureRecognizerDelegate, UIPointerInteractionDelegate {
    var controller: StreamController?
    weak var model: DisplayModel?
    var showsKeyboard = false {
        didSet {
            guard showsKeyboard != oldValue else { return }
            reloadInputViews()
        }
    }
    var onSwitch: ((Int) -> Void)?
    var onCycle: ((Int) -> Void)?

    private var videoLayer: AVSampleBufferDisplayLayer?
    private var lastTap: (time: Date, point: CGPoint, count: Int)?
    private var momentum: CADisplayLink?
    private var velocity = CGPoint.zero
    private var lastMomentumTime: CFTimeInterval = 0
    private var momentumPoint = CGPoint.zero
    private var lastHover = Date.distantPast
    private var dragging = false
    private let emptyInput = UIView(frame: .zero)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = true
        installGestures()
        addInteraction(UIPointerInteraction(delegate: self))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func attach(_ controller: StreamController) {
        guard self.controller !== controller else { return }
        videoLayer?.removeFromSuperlayer()
        self.controller = controller
        let layer = controller.renderer.layer
        self.layer.addSublayer(layer)
        videoLayer = layer
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer?.frame = bounds
        CATransaction.commit()
        controller?.viewSizeChanged(bounds.size, scale: Double(window?.screen.scale ?? traitCollection.displayScale))
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { DispatchQueue.main.async { self.becomeFirstResponder() } }
    }

    // MARK: Geometry

    /// Where the picture is inside the view.
    private var videoRect: CGRect {
        guard let info = controller?.info, info.width > 0, info.height > 0 else { return bounds }
        return AVMakeRect(aspectRatio: CGSize(width: info.width, height: info.height), insideRect: bounds)
    }

    private func normalized(_ point: CGPoint) -> (Double, Double)? {
        let rect = videoRect
        guard rect.width > 0, rect.height > 0 else { return nil }
        let x = (point.x - rect.minX) / rect.width
        let y = (point.y - rect.minY) / rect.height
        guard (-0.02...1.02).contains(x), (-0.02...1.02).contains(y) else { return nil }
        return (Double(min(max(x, 0), 1)), Double(min(max(y, 0), 1)))
    }

    /// Mac points per point on screen, so a finger moves content by the same distance.
    private var macPointsPerPoint: Double {
        guard let window = controller?.window, videoRect.width > 0 else { return 1 }
        return window.frame.width / Double(videoRect.width)
    }

    // MARK: Gestures

    private func installGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        tap.buttonMaskRequired = .primary
        addGestureRecognizer(tap)

        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(rightTapped(_:)))
        twoFingerTap.numberOfTouchesRequired = 2
        addGestureRecognizer(twoFingerTap)

        let secondaryClick = UITapGestureRecognizer(target: self, action: #selector(rightTapped(_:)))
        secondaryClick.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        secondaryClick.buttonMaskRequired = .secondary
        addGestureRecognizer(secondaryClick)

        let touchScroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
        touchScroll.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        touchScroll.maximumNumberOfTouches = 2
        touchScroll.delegate = self
        addGestureRecognizer(touchScroll)

        let wheelScroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
        wheelScroll.allowedTouchTypes = []
        wheelScroll.allowedScrollTypesMask = .all
        addGestureRecognizer(wheelScroll)

        let pointerDrag = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        pointerDrag.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        addGestureRecognizer(pointerDrag)

        let press = UILongPressGestureRecognizer(target: self, action: #selector(dragged(_:)))
        press.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        press.minimumPressDuration = 0.35
        addGestureRecognizer(press)

        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        false
    }

    private func send(_ message: ClientMessage) {
        model?.send(message)
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        stopMomentum()
        becomeFirstResponder()
        let point = recognizer.location(in: self)
        guard let id = controller?.streamId, let (x, y) = normalized(point) else { return }
        var count = 1
        if let last = lastTap, Date().timeIntervalSince(last.time) < 0.4, hypot(last.point.x - point.x, last.point.y - point.y) < 24 {
            count = min(last.count + 1, 3)
        }
        lastTap = (Date(), point, count)
        let modifiers = model?.takeModifiers() ?? []
        send(.pointer(PointerInput(streamId: id, action: .move, x: x, y: y, modifiers: modifiers)))
        send(.pointer(PointerInput(streamId: id, action: .down, x: x, y: y, clickCount: count, modifiers: modifiers)))
        send(.pointer(PointerInput(streamId: id, action: .up, x: x, y: y, clickCount: count, modifiers: modifiers)))
    }

    @objc private func rightTapped(_ recognizer: UITapGestureRecognizer) {
        stopMomentum()
        guard let id = controller?.streamId, let (x, y) = normalized(recognizer.location(in: self)) else { return }
        let modifiers = model?.takeModifiers() ?? []
        send(.pointer(PointerInput(streamId: id, action: .down, button: .right, x: x, y: y, modifiers: modifiers)))
        send(.pointer(PointerInput(streamId: id, action: .up, button: .right, x: x, y: y, modifiers: modifiers)))
    }

    @objc private func scrolled(_ recognizer: UIPanGestureRecognizer) {
        guard let id = controller?.streamId else { return }
        let location = recognizer.location(in: self)
        guard let (x, y) = normalized(location) ?? normalized(CGPoint(x: videoRect.midX, y: videoRect.midY)) else { return }
        let ratio = macPointsPerPoint
        switch recognizer.state {
        case .began:
            stopMomentum()
            let delta = recognizer.translation(in: self)
            recognizer.setTranslation(.zero, in: self)
            send(.scroll(ScrollInput(streamId: id, x: x, y: y, dx: delta.x * ratio, dy: delta.y * ratio, phase: .began)))
        case .changed:
            let delta = recognizer.translation(in: self)
            recognizer.setTranslation(.zero, in: self)
            send(.scroll(ScrollInput(streamId: id, x: x, y: y, dx: delta.x * ratio, dy: delta.y * ratio, phase: .changed)))
        case .ended:
            send(.scroll(ScrollInput(streamId: id, x: x, y: y, dx: 0, dy: 0, phase: .ended)))
            startMomentum(recognizer.velocity(in: self), at: location)
        case .cancelled, .failed:
            send(.scroll(ScrollInput(streamId: id, x: x, y: y, dx: 0, dy: 0, phase: .cancelled)))
        default:
            break
        }
    }

    @objc private func dragged(_ recognizer: UIGestureRecognizer) {
        guard let id = controller?.streamId, let (x, y) = normalized(recognizer.location(in: self)) else {
            if recognizer.state == .ended || recognizer.state == .cancelled, dragging, let id = controller?.streamId {
                dragging = false
                send(.pointer(PointerInput(streamId: id, action: .up, x: 0.5, y: 0.5)))
            }
            return
        }
        switch recognizer.state {
        case .began:
            stopMomentum()
            dragging = true
            let modifiers = model?.takeModifiers() ?? []
            if recognizer is UILongPressGestureRecognizer {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            send(.pointer(PointerInput(streamId: id, action: .move, x: x, y: y, modifiers: modifiers)))
            send(.pointer(PointerInput(streamId: id, action: .down, x: x, y: y, modifiers: modifiers)))
        case .changed:
            send(.pointer(PointerInput(streamId: id, action: .drag, x: x, y: y)))
        case .ended, .cancelled, .failed:
            dragging = false
            send(.pointer(PointerInput(streamId: id, action: .up, x: x, y: y)))
        default:
            break
        }
    }

    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) {
        guard recognizer.state == .changed || recognizer.state == .began, Date().timeIntervalSince(lastHover) > 1 / 60,
              let id = controller?.streamId, let (x, y) = normalized(recognizer.location(in: self)) else { return }
        lastHover = Date()
        send(.pointer(PointerInput(streamId: id, action: .move, x: x, y: y)))
    }

    // MARK: Momentum

    private func startMomentum(_ velocity: CGPoint, at point: CGPoint) {
        guard hypot(velocity.x, velocity.y) > 150 else { return }
        self.velocity = velocity
        momentumPoint = point
        lastMomentumTime = CACurrentMediaTime()
        sendMomentum(.began, dx: 0, dy: 0)
        let link = CADisplayLink(target: self, selector: #selector(momentumStep))
        link.add(to: .main, forMode: .common)
        momentum = link
    }

    @objc private func momentumStep(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let elapsed = now - lastMomentumTime
        lastMomentumTime = now
        let decay = pow(0.998, elapsed * 1000)
        velocity = CGPoint(x: velocity.x * decay, y: velocity.y * decay)
        guard hypot(velocity.x, velocity.y) > 20 else {
            stopMomentum()
            return
        }
        let ratio = macPointsPerPoint
        sendMomentum(.changed, dx: velocity.x * elapsed * ratio, dy: velocity.y * elapsed * ratio)
    }

    private func stopMomentum() {
        guard let momentum else { return }
        momentum.invalidate()
        self.momentum = nil
        sendMomentum(.ended, dx: 0, dy: 0)
    }

    private func sendMomentum(_ phase: ScrollInput.Momentum, dx: Double, dy: Double) {
        guard let id = controller?.streamId, let (x, y) = normalized(momentumPoint) else { return }
        send(.scroll(ScrollInput(streamId: id, x: x, y: y, dx: dx, dy: dy, phase: .none, momentum: phase)))
    }

    // MARK: Pointer

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        // The Mac draws its own pointer into the picture.
        controller?.streamId == nil ? nil : .hidden()
    }

    // MARK: Keyboard

    override var canBecomeFirstResponder: Bool { true }

    override var inputView: UIView? { showsKeyboard ? nil : emptyInput }

    var hasText: Bool { true }

    var autocorrectionType: UITextAutocorrectionType { get { .no } set {} }
    var autocapitalizationType: UITextAutocapitalizationType { get { .none } set {} }
    var smartQuotesType: UITextSmartQuotesType { get { .no } set {} }
    var smartDashesType: UITextSmartDashesType { get { .no } set {} }
    var spellCheckingType: UITextSpellCheckingType { get { .no } set {} }
    var keyboardType: UIKeyboardType { get { .asciiCapable } set {} }

    func insertText(_ text: String) {
        guard let model else { return }
        if text == "\n" {
            model.press(MacKey.return)
        } else if !model.stickyModifiers.isEmpty, text.count == 1, let code = KeyCharacters.keyCode(for: text) {
            model.press(code)
        } else {
            model.send(.text(text))
        }
    }

    func deleteBackward() {
        model?.press(MacKey.delete)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            guard let key = press.key else { continue }
            handled = true
            sendKey(key, down: true)
        }
        if !handled { super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            guard let key = press.key else { continue }
            handled = true
            sendKey(key, down: false)
        }
        if !handled { super.pressesEnded(presses, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        pressesEnded(presses, with: event)
    }

    private func sendKey(_ key: UIKey, down: Bool) {
        let usage = key.keyCode.rawValue
        guard !MacKey.isModifier(hidUsage: usage), let code = MacKey.keyCode(hidUsage: usage) else { return }
        var modifiers = Modifiers(key.modifierFlags)
        if down, let sticky = model?.takeModifiers() { modifiers.formUnion(sticky) }
        send(.key(KeyInput(keyCode: code, down: down, modifiers: modifiers)))
    }

    override var keyCommands: [UIKeyCommand]? {
        guard model?.preferences.switchingShortcuts == true else { return nil }
        var commands = (1...9).map { number in
            let command = UIKeyCommand(input: "\(number)", modifierFlags: .command, action: #selector(switchWindow(_:)))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
        for flags: UIKeyModifierFlags in [.control, [.control, .shift]] {
            let command = UIKeyCommand(input: "\t", modifierFlags: flags, action: #selector(cycleWindow(_:)))
            command.wantsPriorityOverSystemBehavior = true
            commands.append(command)
        }
        return commands
    }

    @objc private func switchWindow(_ command: UIKeyCommand) {
        if let input = command.input, let number = Int(input) { onSwitch?(number - 1) }
    }

    @objc private func cycleWindow(_ command: UIKeyCommand) {
        onCycle?(command.modifierFlags.contains(.shift) ? -1 : 1)
    }
}

extension Modifiers {
    init(_ flags: UIKeyModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.alternate) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.alphaShift) { insert(.capsLock) }
    }
}

/// Characters from the software keyboard that need a real key (for sticky modifiers), US layout.
enum KeyCharacters {
    static func keyCode(for text: String) -> UInt16? {
        guard let scalar = text.lowercased().unicodeScalars.first, scalar.isASCII else { return nil }
        let value = Int(scalar.value)
        switch scalar {
        case "a"..."z": return MacKey.keyCode(hidUsage: 0x04 + value - 97)
        case "1"..."9": return MacKey.keyCode(hidUsage: 0x1E + value - 49)
        case "0": return MacKey.keyCode(hidUsage: 0x27)
        case " ": return MacKey.space
        case ",": return 0x2B
        case ".": return 0x2F
        case "/": return 0x2C
        case "-": return 0x1B
        case "=": return 0x18
        default: return nil
        }
    }
}

struct StreamRepresentable: UIViewRepresentable {
    let controller: StreamController
    let model: DisplayModel
    var showsKeyboard: Bool
    var onSwitch: (Int) -> Void
    var onCycle: (Int) -> Void

    func makeUIView(context: Context) -> StreamUIView {
        let view = StreamUIView()
        view.model = model
        view.attach(controller)
        return view
    }

    func updateUIView(_ view: StreamUIView, context: Context) {
        view.model = model
        view.attach(controller)
        view.showsKeyboard = showsKeyboard
        view.onSwitch = onSwitch
        view.onCycle = onCycle
        if !view.isFirstResponder, view.window != nil { view.becomeFirstResponder() }
    }
}
#endif
