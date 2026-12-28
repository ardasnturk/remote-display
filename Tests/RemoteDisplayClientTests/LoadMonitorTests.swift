import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@MainActor struct LoadMonitorTests {
    private func status(reportsLoad: Bool?) -> HostMessage {
        .status(HostStatus(macName: "Mac", version: "1", screenRecording: true, accessibility: true, reportsLoad: reportsLoad))
    }

    @Test func aMacThatDoesNotReportItIsNeverAsked() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        fake.push(status(reportsLoad: nil))
        await settle()
        let monitor = LoadMonitor()
        await monitor.run(model)
        #expect(monitor.current == nil)
        #expect(!fake.messages.contains(.load))
    }

    @Test func itAsksWhileShownAndKeepsAShortHistory() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        fake.push(status(reportsLoad: true))
        await settle()
        let monitor = LoadMonitor()
        let showing = Task { await monitor.run(model) }
        await settle()
        showing.cancel()
        await showing.value
        #expect(monitor.current?.cpu == 0.5)
        for _ in 0..<100 { monitor.add(MacLoad(cpu: 0, memory: 0, received: 0, sent: 0)) }
        #expect(monitor.history.count == ConnectionMonitor.history)
    }
}
