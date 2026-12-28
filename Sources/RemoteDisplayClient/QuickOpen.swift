import Foundation
import RemoteDisplayKit

/// Something on the Mac that can be found by typing.
enum QuickOpenItem: Identifiable, Hashable {
    case display(MacDisplay)
    case window(MacWindow)
    case app(MacApp)

    var id: String {
        switch self {
        case .display(let display): "display \(display.id)"
        case .window(let window): "window \(window.id)"
        case .app(let app): "app \(app.bundleId)"
        }
    }

    private var names: [String] {
        switch self {
        case .display(let display): [display.name]
        case .window(let window): [window.appName, window.displayTitle]
        case .app(let app): [app.name]
        }
    }

    /// How well it matches: 0 when a name begins with the text, 1 when a later word does,
    /// 2 when the text is anywhere inside; nil when it isn't.
    func rank(_ text: String) -> Int? {
        names.compactMap { name -> Int? in
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            guard let match = name.range(of: text, options: options) else { return nil }
            if match.lowerBound == name.startIndex { return 0 }
            let wordStart = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .contains { $0.range(of: text, options: options.union(.anchored)) != nil }
            return wordStart ? 1 : 2
        }.min()
    }

    /// Everything that matches, the best first; windows before apps when equally good, since
    /// they are already open. An app with an open window is found through that window.
    static func results(for text: String, displays: [MacDisplay], windows: [MacWindow], apps: [MacApp]) -> [QuickOpenItem] {
        let open = Set(windows.compactMap(\.bundleId))
        let all = windows.map(QuickOpenItem.window) + displays.map(QuickOpenItem.display)
            + apps.filter { !open.contains($0.bundleId) }.map(QuickOpenItem.app)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return all }
        return all.enumerated()
            .compactMap { index, item in item.rank(text).map { (rank: $0, index: index, item: item) } }
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .map(\.item)
    }
}

#if os(iOS)
import SwiftUI

/// Type a few letters of a window, app or display, and Return opens the first one found.
struct QuickOpenView: View {
    let model: DisplayModel
    let open: (QuickOpenItem) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let results = QuickOpenItem.results(for: text, displays: model.displays, windows: model.windows, apps: model.apps)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Window or app"), text: $text)
                    .focused($focused)
                    .submitLabel(.go)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { if let first = results.first { open(first) } }
                Button(L("Cancel"), systemImage: "xmark.circle.fill") { dismiss() }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
            .font(.title3)
            .padding(.horizontal, 18)
            .padding(.top, 24)
            .padding(.bottom, 14)
            Divider()
            if results.isEmpty {
                ContentUnavailableView.search(text: text)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { item in
                            Button { open(item) } label: {
                                QuickOpenRow(model: model, item: item, first: item == results.first)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }
                .scrollDismissesKeyboard(.never)
            }
        }
        .onAppear { focused = true }
        .task { await model.refresh() }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
    }
}

private struct QuickOpenRow: View {
    let model: DisplayModel
    let item: QuickOpenItem
    /// Return opens this one.
    let first: Bool

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.medium)).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if first { Image(systemName: "return").font(.footnote.bold()).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(first ? AnyShapeStyle(.primary.opacity(0.08)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var icon: some View {
        switch item {
        case .display: Image(systemName: "display").font(.title3).foregroundStyle(.tint)
        case .window(let window): AppIconView(image: model.icon(window.bundleId), size: 32)
        case .app(let app): AppIconView(image: model.icon(app.bundleId), size: 32)
        }
    }

    private var title: String {
        switch item {
        case .display(let display): display.name
        case .window(let window): window.displayTitle
        case .app(let app): app.name
        }
    }

    private var detail: String {
        switch item {
        case .display: L("Whole Screen")
        case .window(let window): window.appName
        case .app: L("Open App")
        }
    }
}
#endif
