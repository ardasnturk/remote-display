import Foundation
import Synchronization
import RemoteDisplayKit
@testable import RemoteDisplayClient

/// A Mac that answers in memory and records what the viewer sends.
final class FakeConnection: DisplayConnection {
    let mac: PairedMac
    let events: AsyncStream<HostMessage>
    let path: ConnectionPath? = .local
    private let pushes: AsyncStream<HostMessage>.Continuation
    private let log = Mutex<[ClientMessage]>([])
    private let nextStream = Atomic<UInt32>(1)

    /// How long the Mac takes to start a stream.
    let openDelay: Duration

    init(id: String = "fake", openDelay: Duration = .zero) {
        mac = PairedMac(id: id, name: "Fake Mac", publicKey: Data(count: 32), addresses: [], port: 47900)
        self.openDelay = openDelay
        (events, pushes) = AsyncStream.makeStream(of: HostMessage.self)
    }

    var isClosed: Bool { closed.load(ordering: .relaxed) }
    private let closed = Atomic<Bool>(false)
    var messages: [ClientMessage] { log.withLock { $0 } }
    var openedStreams: Int { messages.filter { if case .openStream = $0 { true } else { false } }.count }

    func send(_ message: ClientMessage) { log.withLock { $0.append(message) } }

    func request(_ message: ClientMessage, timeout: Double) async throws -> HostMessage {
        log.withLock { $0.append(message) }
        switch message {
        case .openStream(let request):
            if openDelay > .zero { try? await Task.sleep(for: openDelay) }
            let id = nextStream.add(1, ordering: .relaxed).oldValue
            return .streamStarted(StreamInfo(streamId: id, target: request.target, width: 1600, height: 1000, title: "Doc", appName: "App"))
        case .listWindows: return .windows(WindowList(windows: [], displays: []))
        case .listApps: return .apps([])
        case .load: return .load(MacLoad(cpu: 0.5, memory: 0.25, received: 2000, sent: 1000))
        default: return .ok
        }
    }

    func onVideo(_ streamId: UInt32, _ handler: (@Sendable (VideoPacket) -> Void)?) {}
    func close() { closed.store(true, ordering: .relaxed) }

    func push(_ message: HostMessage) { pushes.yield(message) }

    /// The connection drops.
    func drop() { pushes.finish() }
}

@MainActor func connectedModel(_ fake: FakeConnection) async -> DisplayModel {
    let model = DisplayModel(store: PairingStore(defaultsKey: "test.\(UUID())", keychainService: "test"), device: DeviceInfo(name: "Test", platform: "macOS", appVersion: "0"))
    await model.run { fake }
    return model
}

func settle(_ milliseconds: Int = 50) async {
    try? await Task.sleep(for: .milliseconds(milliseconds))
}
