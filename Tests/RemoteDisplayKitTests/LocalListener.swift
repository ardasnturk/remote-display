import Foundation
import Network

/// Accepts TCP connections on this Mac and does nothing with them.
final class LocalListener: Sendable {
    private let listener: NWListener

    init() throws {
        listener = try NWListener(using: .tcp)
        listener.newConnectionHandler = { $0.start(queue: .global()) }
        listener.start(queue: .global())
    }

    func port() async throws -> UInt16 {
        for _ in 0..<100 {
            if case .ready = listener.state, let port = listener.port { return port.rawValue }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CancellationError()
    }

    func close() { listener.cancel() }
}
