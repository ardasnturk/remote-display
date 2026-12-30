import Testing
import RemoteDisplayKit
@testable import RemoteDisplayHost

struct StreamPacingTests {
    let request = StreamRequest(target: .display(1), viewWidth: 1600, viewHeight: 900, scale: 2, fit: false)

    @Test func onlyNewestImageWaitsForTheEncoder() {
        let latest = LatestFrame<Int>()
        #expect(latest.offer(1))
        for index in 2...1000 { #expect(!latest.offer(index)) }
        #expect(latest.take() == 1000)
        #expect(latest.offer(1001))
        latest.stop()
        #expect(latest.take() == nil)
        #expect(!latest.offer(1002))
    }

    @Test func boundsQueueByTimeAndRecoversAfterCongestion() {
        var pacing = StreamPacing(request: request, remote: false, count: 1)
        #expect(pacing.queueLimit == 75_000)
        let delivery = VideoDelivery()
        #expect((pacing.admit(bytes: 80_000, delivery: delivery, at: 0)) == false)
        let reduced = pacing.bitrate
        #expect(reduced < 12_000_000)
        #expect((pacing.admit(bytes: 80_000, delivery: delivery, at: 0.1)) == false)
        #expect(pacing.bitrate == reduced)
        for second in 1...4 {
            _ = pacing.admit(bytes: 80_000, delivery: delivery, at: Double(second))
            pacing.tick(at: Double(second), overwritten: 0)
        }
        #expect(pacing.longEdge < 2560)
        for second in 5...45 {
            for _ in 0..<60 { _ = pacing.admit(bytes: 0, delivery: delivery, at: Double(second)) }
            pacing.tick(at: Double(second), overwritten: 0)
        }
        #expect(pacing.longEdge == 2560)
        #expect(pacing.bitrate == pacing.ceiling)
    }

    @Test func sharesCapacityAndReactsToEncoderPressure() {
        var local = StreamPacing(request: request, remote: false, count: 1)
        let remote = StreamPacing(request: request, remote: true, count: 1)
        #expect(remote.longEdge < local.longEdge)
        #expect(remote.bitrate < local.bitrate)
        local.configure(request: request, count: 5)
        #expect(local.longEdge <= 1300)
        #expect(local.ceiling * 5 <= 24_000_000)
        for i in 1...9 { local.tick(at: Double(i), overwritten: 20) }
        #expect(local.captureFPS == 30)
    }

    @Test func aLongButStableRouteDoesNotCountAsBacklog() {
        var delivery = VideoDelivery()
        delivery.sent(1, at: 1)
        delivery.received(1, at: 1.12)
        for index in 2...9 { delivery.sent(Int64(index), at: 2) }
        #expect(!delivery.full(fps: 60))
        #expect(delivery.delay == 0)
        delivery.received(999, at: 2.1)
        #expect(delivery.outstanding == 8)
        #expect(delivery.stalled(at: 5.5))
        delivery.received(9, at: 5.6)
        #expect(delivery.outstanding == 0)
        #expect(delivery.delay > 0.075)
        #expect(!delivery.stalled(at: 10))
    }
}
