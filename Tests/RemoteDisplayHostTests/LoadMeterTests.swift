import Testing
import RemoteDisplayKit
@testable import RemoteDisplayHost

struct LoadMeterTests {
    private func sample(_ start: ContinuousClock.Instant, after seconds: Double, busy: UInt32, idle: UInt32, _ traffic: [String: (UInt32, UInt32)]) -> LoadMeter.Sample {
        LoadMeter.Sample(time: start + .seconds(seconds), busy: busy, idle: idle, traffic: traffic.mapValues { .init(received: $0.0, sent: $0.1) })
    }

    @Test func ratesAreTheDifferenceOverTime() {
        let start = ContinuousClock.now
        let load = LoadMeter.load(from: sample(start, after: 0, busy: 100, idle: 100, ["en0": (1000, 500)]),
                                  to: sample(start, after: 2, busy: 130, idle: 170, ["en0": (5000, 700), "en7": (9_000_000, 9_000_000)]), memory: 0.5)
        #expect(load.cpu == 0.3)
        // An interface that just appeared doesn't count yet.
        #expect(load.received == 2000)
        #expect(load.sent == 100)
    }

    @Test func countersThatStartAgainStayRight() {
        let start = ContinuousClock.now
        let load = LoadMeter.load(from: sample(start, after: 0, busy: .max - 9, idle: .max, ["en0": (.max - 99, 0)]),
                                  to: sample(start, after: 1, busy: 10, idle: 19, ["en0": (100, 0)]), memory: 0)
        #expect(load.cpu == 0.5)
        #expect(load.received == 200)
    }

    @Test func thisMacCanBeMeasured() async throws {
        let load = try await LoadMeter().read()
        #expect((0...1).contains(load.cpu))
        #expect(load.memory > 0.05 && load.memory <= 1)
        #expect(load.received >= 0 && load.sent >= 0)
    }
}
