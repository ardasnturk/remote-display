import SwiftUI

/// The colours behind the shelf.
enum ShelfTheme: String, CaseIterable, Identifiable {
    case sky, dusk, forest, graphite

    static let key = "remoteDisplay.theme"

    var id: Self { self }

    var title: String {
        switch self {
        case .sky: String(localized: "Sky")
        case .dusk: String(localized: "Dusk")
        case .forest: String(localized: "Forest")
        case .graphite: String(localized: "Graphite")
        }
    }
}

/// A small picture of each theme to choose from.
struct ThemeSwatches: View {
    @AppStorage(ShelfTheme.key) private var theme = ShelfTheme.sky

    var body: some View {
        HStack(spacing: 12) {
            ForEach(ShelfTheme.allCases) { choice in
                Button { theme = choice } label: {
                    VStack(spacing: 6) {
                        Waves(theme: choice)
                            .frame(height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(choice == theme ? Color.accentColor : .primary.opacity(0.12), lineWidth: choice == theme ? 3 : 1)
                            }
                        Text(choice.title).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(choice == theme ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: theme)
    }
}
