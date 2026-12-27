import SwiftUI
import RemoteDisplayKit

/// A small drawing of a Mac. It is drawn on a 120 × 84 canvas and scaled to `width`.
struct MacArt: View {
    let kind: MacKind
    var width: CGFloat = 120

    private static let size = CGSize(width: 120, height: 84)

    var body: some View {
        drawing
            .frame(width: Self.size.width, height: Self.size.height, alignment: .bottom)
            .scaleEffect(width / Self.size.width)
            .frame(width: width, height: width * Self.size.height / Self.size.width)
            .shadow(color: .black.opacity(0.22), radius: 8, y: 6)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var drawing: some View {
        switch kind {
        case .laptop: Laptop()
        case .mini: Box(width: 78, height: 36, radius: 11).padding(.bottom, 10)
        case .studio: Box(width: 92, height: 54, radius: 9).padding(.bottom, 6)
        case .iMac: Desktop(chin: true)
        case .other: Desktop(chin: false)
        }
    }
}

private let aluminium = LinearGradient(colors: [Color(rgb: 0xF1F2F4), Color(rgb: 0xC4C7CC)], startPoint: .top, endPoint: .bottom)

private struct Laptop: View {
    var body: some View {
        VStack(spacing: 0) {
            Hills()
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 4))
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(bottomLeadingRadius: 2, bottomTrailingRadius: 2).fill(.black).frame(width: 13, height: 4)
                }
                .padding(3)
                .background(.black, in: UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7))
                .frame(width: 96, height: 63)
            UnevenRoundedRectangle(topLeadingRadius: 1, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 1)
                .fill(aluminium)
                .frame(width: 118, height: 6)
                .overlay(alignment: .top) {
                    UnevenRoundedRectangle(bottomLeadingRadius: 2, bottomTrailingRadius: 2).fill(.black.opacity(0.2)).frame(width: 18, height: 2)
                }
        }
        .padding(.bottom, 6)
    }
}

/// Mac mini and Mac Studio: an aluminium box with ports on the front.
private struct Box: View {
    let width: CGFloat
    let height: CGFloat
    let radius: CGFloat

    var body: some View {
        VStack(spacing: -1) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(aluminium)
                .overlay(alignment: .top) {
                    // The top, seen a little from above.
                    UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [.white, Color(rgb: 0xE4E6E9)], startPoint: .top, endPoint: .bottom))
                        .frame(height: 9)
                }
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 6) {
                        Capsule().frame(width: 2.5, height: 7)
                        Capsule().frame(width: 2.5, height: 7)
                    }
                    .foregroundStyle(.black.opacity(0.65))
                    .padding(.leading, 14)
                    .padding(.bottom, 9)
                }
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(.white).frame(width: 2.5, height: 2.5).padding(.trailing, 12).padding(.bottom, 11)
                }
                .frame(width: width, height: height)
            Capsule().fill(Color(rgb: 0x5C5F66)).frame(width: width - 16, height: 3)
        }
    }
}

/// An iMac, or a display on a stand for a Mac we can't tell.
private struct Desktop: View {
    let chin: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Swirl()
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .padding(3)
                    .background(chin ? Color.white : Color.black)
                if chin { Color(rgb: 0xA9C6EA).frame(height: 9) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .frame(width: 98, height: 64)
            Rectangle()
                .fill(chin ? AnyShapeStyle(Color(rgb: 0x93B4DC)) : AnyShapeStyle(aluminium))
                .frame(width: 24, height: 12)
            Capsule()
                .fill(chin ? AnyShapeStyle(Color(rgb: 0xB9D2F0)) : AnyShapeStyle(aluminium))
                .frame(width: 36, height: 3)
        }
        .padding(.bottom, 2)
    }
}

/// Hills at dusk.
private struct Hills: View {
    var body: some View {
        Canvas { context, size in
            let all = Path(CGRect(origin: .zero, size: size))
            context.fill(all, with: .linearGradient(
                Gradient(colors: [Color(rgb: 0x4B3A7C), Color(rgb: 0xE07A6B), Color(rgb: 0xFFC07A)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.8)
            ))
            for (height, bump, color) in [(0.52, 0.16, 0x9A4E74), (0.66, -0.14, 0x5E3568), (0.80, 0.10, 0x2A1D44)] as [(CGFloat, CGFloat, UInt32)] {
                let hill = Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height * height))
                    path.addCurve(
                        to: CGPoint(x: size.width, y: size.height * (height - 0.04)),
                        control1: CGPoint(x: size.width * 0.35, y: size.height * (height - bump * 1.6)),
                        control2: CGPoint(x: size.width * 0.65, y: size.height * (height + bump * 1.6))
                    )
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.addLine(to: CGPoint(x: 0, y: size.height))
                    path.closeSubpath()
                }
                context.fill(hill, with: .color(Color(rgb: color)))
            }
        }
    }
}

/// Bands of pink and violet.
private struct Swirl: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(rgb: 0xFF7AA8), Color(rgb: 0xC2246B)]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)
            ))
            for (offset, color) in [(0.15, 0xF0408A), (0.45, 0xA31C6C), (0.75, 0x6A1B78)] as [(CGFloat, UInt32)] {
                let band = Path { path in
                    path.move(to: CGPoint(x: size.width * offset, y: size.height))
                    path.addQuadCurve(to: CGPoint(x: size.width, y: size.height * (offset - 0.1)), control: CGPoint(x: size.width * (offset + 0.1), y: size.height * 0.35))
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                }
                context.fill(band, with: .color(Color(rgb: color).opacity(0.75)))
            }
        }
    }
}

#Preview {
    HStack {
        ForEach(MacKind.allCases, id: \.self) { MacArt(kind: $0) }
    }
    .padding()
}
