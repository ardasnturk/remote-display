import SwiftUI
import RemoteDisplayClient
import RemoteDisplayKit

/// How busy a Mac is: processor, memory and network, each with its last moments.
struct LoadView: View {
    let monitor: LoadMonitor

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            column("CPU", lines: [Line(values: monitor.history.map(\.cpu), color: .blue)], top: 1) { percent(monitor.current?.cpu) }
            column("Memory", lines: [Line(values: monitor.history.map(\.memory), color: .purple)], top: 1) { percent(monitor.current?.memory) }
            column("Network", lines: [Line(values: monitor.history.map(\.sent), color: .orange), Line(values: monitor.history.map(\.received), color: .teal)], top: networkTop) {
                VStack(alignment: .leading, spacing: 0) {
                    rate(monitor.current?.received, symbol: "arrow.down", color: .teal)
                        .accessibilityLabel(Text("Received: \(Self.rate(monitor.current?.received))"))
                    rate(monitor.current?.sent, symbol: "arrow.up", color: .orange)
                        .accessibilityLabel(Text("Sent: \(Self.rate(monitor.current?.sent))"))
                }
            }
        }
        .padding(14)
    }

    private struct Line {
        var values: [Double]
        var color: Color
    }

    /// Both directions share a scale. A few stray bytes shouldn't look like a storm.
    private var networkTop: Double {
        max(monitor.history.map { max($0.received, $0.sent) }.max() ?? 0, 50_000)
    }

    private func column(_ title: LocalizedStringKey, lines: [Line], top: Double, @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            value().frame(height: 30, alignment: .leading)
            ZStack {
                ForEach(lines.indices, id: \.self) { index in
                    Sparkline(values: lines[index].values, top: top)
                        .stroke(lines[index].color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(height: 26)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func percent(_ share: Double?) -> some View {
        Text(share?.formatted(.percent.precision(.fractionLength(0))) ?? "–")
            .font(.title3.weight(.semibold).monospacedDigit())
            .contentTransition(.numericText())
            .animation(.smooth, value: share)
    }

    private func rate(_ bytes: Double?, symbol: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.caption2.bold()).foregroundStyle(color)
            Text(Self.rate(bytes)).font(.caption.weight(.medium).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
    }

    private static func rate(_ bytes: Double?) -> String {
        guard let bytes else { return "–" }
        return Int64(bytes).formatted(.byteCount(style: .file, spellsOutZero: false)) + "/s"
    }
}
