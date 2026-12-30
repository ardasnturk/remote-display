#if os(macOS)
import Foundation
import RemoteDisplayKit
import Synchronization

/// Keep at most one waiting image. While the encoder is busy the capture queue
/// replaces that image, without holding on to a growing number of IOSurfaces.
final class LatestFrame<Value: Sendable>: Sendable {
    private struct State: Sendable {
        var next: Value?
        var scheduled = false
        var stopped = false
    }
    private let state = Mutex(State())

    func offer(_ value: Value) -> Bool {
        state.withLock {
            guard !$0.stopped else { return false }
            $0.next = value
            if $0.scheduled { return false }
            $0.scheduled = true
            return true
        }
    }

    func take() -> Value? {
        state.withLock {
            defer { $0.next = nil; $0.scheduled = false }
            return $0.next
        }
    }

    func stop() {
        state.withLock { $0.stopped = true; $0.next = nil }
    }
}

/// Delivery times use only the sender's monotonic clock. The viewer echoes
/// the capture timestamp as an identifier, so its wall clock can differ.
struct VideoDelivery: Sendable {
    private var pending: [(stamp: Int64, sent: Double)] = []
    private(set) var minimumRTT: Double?
    private(set) var delay = 0.0
    var outstanding: Int { pending.count }

    mutating func sent(_ stamp: Int64, at now: Double) {
        pending.append((stamp, now))
        if pending.count > 120 { pending.removeFirst() }
    }

    mutating func received(_ stamp: Int64, at now: Double) {
        guard let i = pending.firstIndex(where: { $0.stamp == stamp }) else { return }
        let rtt = max(0, now - pending[i].sent)
        pending.removeFirst(i + 1)
        let base = min(rtt, (minimumRTT ?? rtt) + 0.0001)
        minimumRTT = base
        delay = 0.75 * delay + 0.25 * (rtt - base)
    }

    func stalled(at now: Double) -> Bool {
        guard let first = pending.first else { return false }
        return now - first.sent > 3
    }

    func full(fps: Int) -> Bool {
        // Leave room for the propagation delay and three frames of jitter.
        outstanding >= min(60, 3 + Int(ceil((minimumRTT ?? 0.065) * Double(fps))))
    }
}

/// Bound queueing in units of time, and give adaptation time to take effect
/// before lowering the rate again. All times are monotonic seconds.
struct StreamPacing {
    private(set) var bitrate: Int
    private(set) var level = 0
    private(set) var fps: Int
    private(set) var quality: PictureQuality
    private let remote: Bool
    private var lastCut = -Double.infinity
    private var congestedSince: Double?
    private var lastResize = -Double.infinity
    private var lastRaise = -Double.infinity
    private var count: Int
    private var slowEncoder = 0
    private var frames = 0

    init(request: StreamRequest, remote: Bool, count: Int) {
        self.remote = remote
        self.count = max(1, count)
        fps = min(60, max(15, request.fps))
        quality = request.quality
        bitrate = min(request.quality.maximumBitrate, remote ? 6_000_000 : 12_000_000)
        bitrate = min(bitrate, ceiling)
    }

    var ceiling: Int {
        let limit = quality == .automatic ? (remote ? 12_000_000 : 24_000_000) : quality.maximumBitrate
        return max(1_500_000, limit / count)
    }

    var queueLimit: Int { max(16_384, bitrate / 8 / 20) } // 50 ms

    var longEdge: Int {
        let preferred = switch quality {
        case .automatic: remote ? 1920 : 2560
        case .high: 3840
        case .balanced: 1920
        case .saver: 1280
        }
        let shared = min(Double(preferred), 2880 / sqrt(Double(count)))
        let base = count == 1 ? Double(preferred) : shared
        return max(800, Int(base * pow(0.75, Double(level))))
    }

    var captureFPS: Int { level == 3 ? min(30, fps) : fps }

    mutating func configure(request: StreamRequest, count: Int) {
        self.count = max(1, count)
        fps = min(60, max(15, request.fps))
        quality = request.quality
        bitrate = min(bitrate, ceiling)
    }

    mutating func admit(bytes: Int, delivery: VideoDelivery, at now: Double) -> Bool {
        let full = bytes > queueLimit || delivery.full(fps: captureFPS)
        if full || delivery.delay > 0.075 {
            if congestedSince == nil || now - lastCut >= 1.5 { congestedSince = now }
            if now - lastCut >= 0.35 {
                bitrate = max(1_500_000, bitrate * 7 / 10)
                lastCut = now
            }
        }
        if !full { frames += 1 }
        return !full
    }

    mutating func tick(at now: Double, overwritten: Int) {
        defer { frames = 0 }
        slowEncoder = overwritten >= 5 && overwritten > frames / 5 ? slowEncoder + 1 : 0
        let recentlyCongested = now - lastCut < 1.5
        if !recentlyCongested { congestedSince = nil }
        let sustained = congestedSince.map { lastCut - $0 >= 0.7 } ?? false
        if (slowEncoder >= 2 || sustained), level < 3, now - lastResize >= 3 {
            level += 1
            lastResize = now
            slowEncoder = 0
        } else if frames >= 10, !recentlyCongested, slowEncoder == 0, now - lastRaise >= 1 {
            lastRaise = now
            bitrate = min(ceiling, bitrate * 11 / 10 + 200_000)
            if level > 0, now - lastResize >= 12, now - lastCut >= 10, bitrate >= ceiling / 2 {
                level -= 1
                lastResize = now
            }
        }
    }
}
#endif
