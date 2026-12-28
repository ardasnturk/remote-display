import Observation
import RemoteDisplayKit
import SwiftUI
import Synchronization

/// Counts a stream's video as it arrives, on whichever thread that is.
final class TrafficCounter: Sendable {
    private let counts = Mutex((bytes: 0, frames: 0))

    func add(_ packet: VideoPacket) {
        counts.withLock { $0.bytes += packet.data.count; $0.frames += 1 }
    }

    /// What came since the last call.
    func take() -> (bytes: Int, frames: Int) {
        counts.withLock { counts in
            defer { counts = (0, 0) }
            return counts
        }
    }
}

/// Measures the connection once a second while something shows it.
@MainActor @Observable
public final class ConnectionMonitor {
    /// A round trip to the Mac and back.
    public private(set) var milliseconds: Double?
    /// Megabits per second, newest last.
    public private(set) var rates: [Double] = []
    public private(set) var framesPerSecond = 0
    public nonisolated static let history = 40

    public init() {}

    /// Runs until its task is cancelled. Without a stream it only measures the round trip.
    public func run(_ model: DisplayModel, stream: StreamController? = nil) async {
        rates = []
        framesPerSecond = 0
        _ = stream?.traffic.take()
        var last = ContinuousClock.now
        while !Task.isCancelled {
            milliseconds = await model.roundTrip()
            try? await Task.sleep(for: .seconds(1))
            guard let stream, !Task.isCancelled else { continue }
            let now = ContinuousClock.now
            add(stream.traffic.take(), seconds: (now - last) / .seconds(1))
            last = now
        }
    }

    func add(_ traffic: (bytes: Int, frames: Int), seconds: Double) {
        guard seconds > 0 else { return }
        rates.append(Double(traffic.bytes) * 8 / 1_000_000 / seconds)
        rates.removeFirst(max(0, rates.count - Self.history))
        framesPerSecond = Int((Double(traffic.frames) / seconds).rounded())
    }
}

extension ConnectionPath {
    public var title: String {
        switch self {
        case .local: L("Local")
        case .tailscale: "Tailscale"
        }
    }

    /// "Local · 4 ms"
    public func summary(milliseconds: Double?) -> String {
        guard let milliseconds else { return title }
        let time = Measurement(value: max(1, milliseconds.rounded()), unit: UnitDuration.milliseconds)
        return "\(title) · \(time.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))))"
    }
}

/// How the connection does, in a corner over a stream.
public struct ConnectionInfoView: View {
    let model: DisplayModel
    let controller: StreamController
    @State private var monitor = ConnectionMonitor()

    /// Whether streams show it; the same setting in every window.
    public static let key = "remoteDisplay.connectionInfo"

    public init(model: DisplayModel, controller: StreamController) {
        self.model = model
        self.controller = controller
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(model.path?.summary(milliseconds: monitor.milliseconds) ?? (model.isDemo ? L("Demo") : L("Not connected")),
                  systemImage: model.path == .tailscale ? "point.3.connected.trianglepath.dotted" : "wifi")
                .font(.caption.weight(.semibold))
            Sparkline(values: monitor.rates)
                .stroke(.cyan, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(height: 24)
                .accessibilityHidden(true)
            HStack(spacing: 10) {
                Text(verbatim: "\((monitor.rates.last ?? 0).formatted(.number.precision(.fractionLength(1)))) Mbit/s")
                Text(verbatim: "\(monitor.framesPerSecond.formatted()) fps")
            }
            if let info = controller.info {
                Text(verbatim: "\(Int(info.width)) × \(Int(info.height))").foregroundStyle(.white.opacity(0.7))
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.white)
        .fixedSize()
        .padding(10)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
        // Clicks and touches here still belong to the Mac's picture.
        .allowsHitTesting(false)
        .task(id: ObjectIdentifier(controller)) { await monitor.run(model, stream: controller) }
    }
}

/// A line through `values`, the newest at the trailing edge, scaled to `top` or else to the highest.
public struct Sparkline: Shape {
    var values: [Double]
    var top: Double?

    public init(values: [Double], top: Double? = nil) {
        self.values = values
        self.top = top
    }

    public func path(in rect: CGRect) -> Path {
        guard values.count > 1 else { return Path() }
        let top = top ?? max(values.max() ?? 0, 1)
        let step = rect.width / CGFloat(ConnectionMonitor.history - 1)
        let start = rect.maxX - step * CGFloat(values.count - 1)
        return Path { path in
            path.addLines(values.enumerated().map { index, value in
                CGPoint(x: start + step * CGFloat(index), y: rect.maxY - rect.height * value / top)
            })
        }
    }
}
