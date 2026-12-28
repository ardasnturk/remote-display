#if os(iOS)
import SwiftUI
import UIKit
import RemoteDisplayKit

/// A trackpad for the Mac's pointer: under the picture, or invisible over all of it in full screen.
///
/// * One finger: move the pointer, further the faster the finger goes. Tap: click.
/// * Hold until it taps back, then move: drag; lifting drops.
/// * Two fingers: scroll. Two-finger tap: right click. Pinch: zoom the picture at the pointer.
/// * Three or four fingers: Spaces and Mission Control, as on the picture.
final class TrackpadUIView: UIView, UIGestureRecognizerDelegate {
    /// The picture this trackpad works on right now.
    var stream: () -> StreamUIView? = { nil }

    /// A finger this close to where it went down is still a tap or a hold.
    private static let slop: CGFloat = 4
    private var start = CGPoint.zero
    private var last: (point: CGPoint, time: TimeInterval)?
    private var moving = false
    /// More fingers were down: the one left over doesn't move the pointer.
    private var several = false
    private var grabbed: CGPoint?
    private var dragging = false
    /// Moving the pointer is done with plain touches, which start at once. This only claims the
    /// finger, so a swipe to the right doesn't also leave the screen (iOS goes back from anywhere).
    private let claim = UIPanGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityLabel = L("Trackpad")
        accessibilityTraits = .allowsDirectInteraction

        claim.maximumNumberOfTouches = 1
        claim.cancelsTouchesInView = false
        add(claim)
        add(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let rightTap = UITapGestureRecognizer(target: self, action: #selector(rightTapped))
        rightTap.numberOfTouchesRequired = 2
        add(rightTap)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.35
        add(hold)
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scrolled(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        add(scroll)
        add(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
        let spaces = UIPanGestureRecognizer(target: self, action: #selector(spaceDragged(_:)))
        spaces.minimumNumberOfTouches = 3
        spaces.maximumNumberOfTouches = 5
        add(spaces)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func add(_ recognizer: UIGestureRecognizer) {
        recognizer.delegate = self
        addGestureRecognizer(recognizer)
    }

    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        switch recognizer {
        case is UILongPressGestureRecognizer: !moving && !several
        case let tap as UITapGestureRecognizer where tap.numberOfTouchesRequired == 1: !moving && !several
        case is UIPinchGestureRecognizer: recognizer.numberOfTouches <= 2
        default: true
        }
    }

    /// Pans of the screens around this one wait until the finger turns out not to be for the pointer.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer === claim && other is UIPanGestureRecognizer && other.view !== self
    }

    /// A second finger may still come and scroll.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        recognizer.view === other.view && (recognizer === claim || other === claim)
    }

    // MARK: One finger

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        if (event?.touches(for: self)?.count ?? 1) > 1 {
            several = true
            return
        }
        stream()?.stopMomentum()
        several = false
        moving = false
        start = touch.location(in: self)
        last = (start, touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !several, grabbed == nil, let touch = touches.first, let last else { return }
        let point = touch.location(in: self)
        if !moving {
            guard hypot(point.x - start.x, point.y - start.y) > Self.slop else { return }
            // From here on, so the pointer doesn't jump by the distance that decided it.
            moving = true
            self.last = (point, touch.timestamp)
            return
        }
        self.last = (point, touch.timestamp)
        stream()?.movePointer(by: CGPoint(x: point.x - last.point.x, y: point.y - last.point.y), in: touch.timestamp - last.time, dragging: false)
    }

    @objc private func tapped() {
        stream()?.clickPointer(.left)
    }

    @objc private func rightTapped() {
        stream()?.clickPointer(.right)
    }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            grabbed = point
            last = (point, CACurrentMediaTime())
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .changed:
            guard grabbed != nil, let last else { return }
            // The button goes down with the first move, so holding still does nothing.
            if !dragging {
                guard let stream = stream() else { return }
                dragging = true
                stream.pressPointer(true)
            }
            let now = CACurrentMediaTime()
            self.last = (point, now)
            stream()?.movePointer(by: CGPoint(x: point.x - last.point.x, y: point.y - last.point.y), in: now - last.time, dragging: true)
        default:
            if dragging { stream()?.pressPointer(false) }
            dragging = false
            grabbed = nil
        }
    }

    // MARK: More fingers

    @objc private func scrolled(_ recognizer: UIPanGestureRecognizer) {
        stream()?.scrollAtPointer(recognizer)
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        stream()?.pinchAtPointer(recognizer)
    }

    @objc private func spaceDragged(_ recognizer: UIPanGestureRecognizer) {
        stream()?.spaceDragged(recognizer)
    }
}

struct TrackpadRepresentable: UIViewRepresentable {
    let controller: StreamController

    func makeUIView(context: Context) -> TrackpadUIView { TrackpadUIView() }

    func updateUIView(_ view: TrackpadUIView, context: Context) {
        view.stream = { [weak controller] in controller?.view }
    }
}

/// The trackpad under the picture.
struct TrackpadPanel: View {
    let controller: StreamController

    static let symbol = "rectangle.and.hand.point.up.left.filled"

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 26, style: .continuous) }

    var body: some View {
        TrackpadRepresentable(controller: controller)
            .background(.white.opacity(0.09), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16)))
            .contentShape(shape)
            .frame(maxWidth: 620)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
    }

    /// Enough room for a thumb, and most of the screen for the picture.
    static func height(in total: CGFloat) -> CGFloat {
        min(300, max(120, total * 0.36))
    }
}
#endif
