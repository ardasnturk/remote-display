import SwiftUI
import RemoteDisplayClient

/// The chosen theme behind everything.
struct WaveBackground: View {
    @AppStorage(ShelfTheme.key) private var theme = ShelfTheme.sky

    var body: some View {
        Waves(theme: theme).ignoresSafeArea()
    }
}

/// Soft ribbons of light on a sky, or on the night in dark mode. Drawn, so it fits every size.
struct Waves: View {
    let theme: ShelfTheme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = Palette.of(theme, dark: colorScheme == .dark)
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
        .accessibilityHidden(true)
    }
}

private struct Palette {
    var sky: [Color]
    var ribbons: [Ribbon]

    static func of(_ theme: ShelfTheme, dark: Bool) -> Palette {
        switch theme {
        case .sky: dark ? self.dark : light
        case .dusk: dark
            ? Palette(sky: [0x2A1033, 0x1D0B2A, 0x160821, 0x0B0412], ribbons: [0x6A1B5E, 0xB5432F, 0xD0522F, 0xFF9A5A, 0x8E2A7A, 0xF0567A, 0x7A2E9A, 0xFFB57A])
            : Palette(sky: [0xFFD9B8, 0xFBD0CC, 0xEBB6DA, 0xB48AE0], ribbons: [0xB06CD8, 0xF2908F, 0xFFFFFF, 0xFFC78A, 0xF28CB4, 0xFFB27D, 0xD9A6F5, 0xFFFFFF])
        case .forest: dark
            ? Palette(sky: [0x06231F, 0x051A1A, 0x041414, 0x020A0B], ribbons: [0x0B4A3C, 0x147A5A, 0x1C8F6A, 0x7BE0A0, 0x0F6A60, 0x2FB58A, 0x1C6A5A, 0x9BE8C0])
            : Palette(sky: [0xD3F0E2, 0xDDF1E0, 0xBFE3CF, 0x84C4AC], ribbons: [0x5FB094, 0x9AD3A8, 0xFFFFFF, 0xC4F0B0, 0x74C9A8, 0xB4E8A8, 0xA5DCC8, 0xFFFFFF])
        case .graphite: dark
            ? Palette(sky: [0x1B1D22, 0x15171B, 0x101114, 0x08090B], ribbons: [0x2A2D34, 0x3E434D, 0x4A505C, 0x8D96A5, 0x343942, 0x5C6472, 0x3A3F49, 0xA5AEBD])
            : Palette(sky: [0xE9ECF0, 0xE2E5EA, 0xD0D4DB, 0xACB2BD], ribbons: [0x9BA2AF, 0xBCC2CC, 0xFFFFFF, 0xDDE2E9, 0xA9B1BE, 0xCDD3DC, 0xC3C9D3, 0xFFFFFF])
        }
    }

    /// The same four ribbons in other colours, two for each.
    init(sky: [UInt32], ribbons colors: [UInt32]) {
        self.sky = sky.map { Color(rgb: $0) }
        let shapes = Self.light.ribbons
        ribbons = shapes.indices.map { index in
            var ribbon = shapes[index]
            ribbon.colors = [Color(rgb: colors[index * 2]).opacity(0.85), Color(rgb: colors[index * 2 + 1]).opacity(0.85)]
            return ribbon
        }
    }

    init(sky: [Color], ribbons: [Ribbon]) {
        self.sky = sky
        self.ribbons = ribbons
    }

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
        if #available(iOS 26, macOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.22)))
        }
    }
}

#if os(iOS)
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
#endif
