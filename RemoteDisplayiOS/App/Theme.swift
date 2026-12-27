import SwiftUI
import RemoteDisplayClient

/// Soft ribbons of light on a blue sky, or on the night in dark mode. Drawn, so it fits every screen.
struct WaveBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = colorScheme == .dark ? Palette.dark : Palette.light
        ZStack {
            LinearGradient(colors: palette.sky, startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                for ribbon in palette.ribbons {
                    var layer = context
                    layer.addFilter(.blur(radius: ribbon.blur * size.width / 400))
                    layer.fill(
                        ribbon.path(in: size),
                        with: .linearGradient(
                            Gradient(colors: ribbon.colors),
                            startPoint: CGPoint(x: 0, y: size.height), endPoint: CGPoint(x: size.width, y: size.height * 0.3)
                        )
                    )
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct Palette {
    var sky: [Color]
    var ribbons: [Ribbon]

    static let light = Palette(
        sky: [Color(rgb: 0xB9DDFB), Color(rgb: 0xDCE6FA), Color(rgb: 0xCFCBF6), Color(rgb: 0x9D96F0)],
        ribbons: [
            Ribbon(left: 0.98, right: 0.34, width: 0.60, blur: 22, colors: [Color(rgb: 0x8278EC), Color(rgb: 0x8E9BF6).opacity(0.8)]),
            Ribbon(left: 0.80, right: 0.24, width: 0.09, blur: 7, colors: [.white.opacity(0.9), Color(rgb: 0x9BE8F7)]),
            Ribbon(left: 0.88, right: 0.33, width: 0.06, blur: 2.5, colors: [Color(rgb: 0x8FA8FF), Color(rgb: 0x6FE0F5)]),
            Ribbon(left: 1.00, right: 0.50, width: 0.035, blur: 1.5, colors: [Color(rgb: 0xB7B4FF).opacity(0.5), .white.opacity(0.8)]),
        ]
    )

    static let dark = Palette(
        sky: [Color(rgb: 0x071A33), Color(rgb: 0x070F26), Color(rgb: 0x0A0B24), Color(rgb: 0x05061A)],
        ribbons: [
            Ribbon(left: 0.92, right: 0.32, width: 0.34, blur: 30, colors: [Color(rgb: 0x2A1470), Color(rgb: 0x0B4FD6).opacity(0.85)]),
            Ribbon(left: 0.82, right: 0.25, width: 0.06, blur: 6, colors: [Color(rgb: 0x5B2BD0), Color(rgb: 0x1BB6E8)]),
            Ribbon(left: 0.90, right: 0.36, width: 0.08, blur: 3, colors: [Color(rgb: 0x2036C8), Color(rgb: 0x1F7BFF)]),
            Ribbon(left: 1.03, right: 0.52, width: 0.03, blur: 1.5, colors: [Color(rgb: 0x3A2BB8).opacity(0.6), Color(rgb: 0x57C8FF).opacity(0.8)]),
        ]
    )
}

/// A band that rises from the lower left to the right edge. Heights are parts of the screen's.
private struct Ribbon {
    var left: CGFloat
    var right: CGFloat
    var width: CGFloat
    var blur: CGFloat
    var colors: [Color]

    func path(in size: CGSize) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * size.width, y: y * size.height) }
        return Path { path in
            path.move(to: point(-0.15, left))
            path.addCurve(to: point(1.15, right), control1: point(0.40, left - 0.04), control2: point(0.85, right + 0.26))
            path.addLine(to: point(1.15, right + width))
            path.addCurve(to: point(-0.15, left + width * 0.5), control1: point(0.90, right + 0.28 + width), control2: point(0.45, left + width * 0.7))
            path.closeSubpath()
        }
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

extension View {
    /// Liquid Glass, or frosted glass before iOS 26.
    @ViewBuilder func glassCard(cornerRadius: CGFloat = 26) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.22)))
        }
    }
}

extension DisplayStyle {
    /// The app's own look: the waves behind, a glass card around every window.
    static var waves: DisplayStyle {
        DisplayStyle(
            background: AnyView(WaveBackground()),
            cardFill: AnyShapeStyle(.primary.opacity(0.06)),
            screenFill: AnyShapeStyle(LinearGradient(
                colors: [Color(rgb: 0x3E8BFF), Color(rgb: 0x5B4BE0)], startPoint: .topLeading, endPoint: .bottomTrailing
            )),
            panel: AnyShapeStyle(.regularMaterial)
        )
    }
}
