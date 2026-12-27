import CoreGraphics
import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@MainActor struct ConnectionMonitorTests {
    @Test func ratesAreMegabitsPerSecond() {
        let monitor = ConnectionMonitor()
        monitor.add((bytes: 2_500_000, frames: 118), seconds: 2)
        #expect(monitor.rates == [10])
        #expect(monitor.framesPerSecond == 59)
        for _ in 0..<100 { monitor.add((bytes: 0, frames: 0), seconds: 1) }
        #expect(monitor.rates.count == ConnectionMonitor.history)
        monitor.add((bytes: 1, frames: 1), seconds: 0)
        #expect(monitor.framesPerSecond == 0)
    }

    @Test func theRoundTripNeedsAConnection() async {
        let model = await connectedModel(FakeConnection())
        #expect(await model.roundTrip() != nil)
        model.disconnect()
        #expect(await model.roundTrip() == nil)
    }

    @Test func theLineStaysInItsBox() {
        let box = CGRect(x: 0, y: 0, width: 78, height: 20)
        #expect(Sparkline(values: [3]).path(in: box).isEmpty)
        let bounds = Sparkline(values: [0, 40, 12]).path(in: box).boundingRect
        #expect(box.insetBy(dx: -0.01, dy: -0.01).contains(bounds))
        #expect(bounds.maxX == box.maxX)
    }
}
