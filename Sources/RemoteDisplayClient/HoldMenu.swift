#if os(iOS)
import SwiftUI
import UIKit
import RemoteDisplayKit

/// The hold menu: a ring of round buttons that springs out around the finger.
///
/// Slide onto a button and lift, or lift first and tap. The first ring holds the sections
/// (Clicks, Edit, Spaces, View, Windows); a section turns the ring into its commands, and
/// the middle button goes back, or closes the menu from the first ring.
struct HoldMenu: Equatable {
    var paneId: UUID
    /// Where the finger went down, in window coordinates.
    var location: CGPoint
    /// The point of the picture under it, 0…1.
    var content: CGPoint
    var page: HoldPage = .root
    /// The finger while it is still down, in window coordinates.
    var finger: CGPoint?
    /// Where the finger lifted, if it might be over a button.
    var lift: CGPoint?
}

enum HoldPage: Hashable {
    case root, clicks, edit, spaces, view, windows
}

enum HoldAction: Hashable {
    case page(HoldPage)
    case rightClick, doubleClick, tripleClick
    case copy, paste, cut, selectAll, undo, redo
    case space(SpaceMove)
    case zoomIn, fit, keyboard, fullScreen
    case addWindow, replaceWindow, closePane
}

struct HoldItem: Identifiable {
    let action: HoldAction
    let title: String
    let symbol: String
    var id: HoldAction { action }

    init(_ action: HoldAction, _ title: String, _ symbol: String) {
        self.action = action
        self.title = title
        self.symbol = symbol
    }
}

struct HoldMenuView: View {
    let menu: HoldMenu
    let items: [HoldItem]
    var select: (HoldAction) -> Void
    var dismiss: () -> Void
    @State private var shown = false
    @State private var hovered: HoldAction?

    private let radius: CGFloat = 100
    private let button: CGFloat = 58

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            let center = clampedCenter(CGPoint(x: menu.location.x - origin.x, y: menu.location.y - origin.y), in: proxy.size)
            ZStack {
                Color.black.opacity(shown ? 0.3 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: dismiss)
                // The ring's track.
                Circle()
                    .strokeBorder(.white.opacity(0.18), lineWidth: button + 8)
                    .frame(width: radius * 2 + button + 8, height: radius * 2 + button + 8)
                    .background(Circle().fill(.ultraThinMaterial).opacity(0.0))
                    .scaleEffect(shown ? 1 : 0.3)
                    .opacity(shown ? 1 : 0)
                    .position(center)
                    .allowsHitTesting(false)
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    itemButton(item)
                        .position(shown ? position(index, of: items.count, around: center) : center)
                        .scaleEffect(shown ? 1 : 0.2)
                        .opacity(shown ? 1 : 0)
                        .animation(.spring(response: 0.38, dampingFraction: 0.72).delay(Double(index) * 0.025), value: shown)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
                centerButton
                    .position(center)
                    .scaleEffect(shown ? 1 : 0.5)
                    .opacity(shown ? 1 : 0)
            }
            .id(menu.page)
            .onChange(of: menu.finger) { _, finger in
                hovered = finger.flatMap { item(at: local($0, origin), around: center) }
            }
            .onChange(of: menu.lift) { _, lift in
                guard let lift else { return }
                hovered = nil
                if let action = item(at: local(lift, origin), around: center) { select(action) }
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.75)) { shown = true }
        }
        .sensoryFeedback(.selection, trigger: hovered) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.8), trigger: menu.page)
    }

    private func itemButton(_ item: HoldItem) -> some View {
        let isHovered = hovered == item.action
        return Button { select(item.action) } label: {
            VStack(spacing: 4) {
                Image(systemName: item.symbol)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(isHovered ? Color.white : Color.primary)
                    .frame(width: button, height: button)
                    .background {
                        Circle().fill(isHovered ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.regularMaterial))
                    }
                    .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                Text(item.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.5), in: Capsule())
                    .frame(width: 92)
            }
            .scaleEffect(isHovered ? 1.15 : 1)
            .animation(.snappy(duration: 0.15), value: isHovered)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
    }

    private var centerButton: some View {
        Button {
            if menu.page == .root { dismiss() } else { select(.page(.root)) }
        } label: {
            Image(systemName: menu.page == .root ? "xmark" : "chevron.backward")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Circle().fill(.black.opacity(0.55)))
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(menu.page == .root ? L("Close") : L("Back"))
    }

    /// Button `index` of `count`, clockwise from the top.
    private func position(_ index: Int, of count: Int, around center: CGPoint) -> CGPoint {
        let angle = -Double.pi / 2 + Double(index) * 2 * .pi / Double(max(count, 1))
        return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    private func item(at point: CGPoint, around center: CGPoint) -> HoldAction? {
        let positions = items.indices.map { position($0, of: items.count, around: center) }
        guard let nearest = positions.indices.min(by: { distance(positions[$0], point) < distance(positions[$1], point) }),
              distance(positions[nearest], point) < button * 0.75 else { return nil }
        return items[nearest].action
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private func local(_ point: CGPoint, _ origin: CGPoint) -> CGPoint {
        CGPoint(x: point.x - origin.x, y: point.y - origin.y)
    }

    /// Keeps the whole ring, labels included, on screen.
    private func clampedCenter(_ point: CGPoint, in size: CGSize) -> CGPoint {
        let reach = radius + button / 2 + 22
        let x = size.width > reach * 2 ? min(max(point.x, reach), size.width - reach) : size.width / 2
        let y = size.height > reach * 2 ? min(max(point.y, reach), size.height - reach) : size.height / 2
        return CGPoint(x: x, y: y)
    }
}
#endif
