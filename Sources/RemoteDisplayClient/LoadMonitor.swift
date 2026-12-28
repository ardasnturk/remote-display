import Observation
import RemoteDisplayKit

/// Asks the Mac once a second how busy it is, while something shows it.
@MainActor @Observable
public final class LoadMonitor {
    /// Newest last; as many as a `Sparkline` shows.
    public private(set) var history: [MacLoad] = []
    public var current: MacLoad? { history.last }

    public init() {}

    /// Runs until its task is cancelled, or the Mac stops saying.
    public func run(_ model: DisplayModel) async {
        history = []
        while !Task.isCancelled, model.reportsLoad {
            if let load = await model.load(), !Task.isCancelled { add(load) }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func add(_ load: MacLoad) {
        history.append(load)
        history.removeFirst(max(0, history.count - ConnectionMonitor.history))
    }
}
