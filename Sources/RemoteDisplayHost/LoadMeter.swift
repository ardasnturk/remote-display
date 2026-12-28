#if os(macOS)
import Darwin
import Foundation
import RemoteDisplayKit

/// Measures how busy the Mac is. It works only when asked, so it costs nothing while nobody looks.
actor LoadMeter {
    static let shared = LoadMeter()

    /// Counters that only go up. The rates are the difference between two of these.
    struct Sample: Sendable {
        var time: ContinuousClock.Instant
        var busy: UInt32
        var idle: UInt32
        /// Received and sent bytes of each interface.
        var traffic: [String: Traffic]
    }

    struct Traffic: Sendable, Equatable {
        var received: UInt32
        var sent: UInt32
    }

    private var last: Sample?
    private var answer: MacLoad?

    func read() async throws -> MacLoad {
        // Two devices looking at once share an answer; too short a time measures nothing.
        if let last, let answer, ContinuousClock.now - last.time < .milliseconds(500) { return answer }
        // The first answer, or one after a pause, is about now and not about the time since.
        if last.map({ ContinuousClock.now - $0.time > .seconds(5) }) ?? true {
            answer = nil
            last = Self.sample()
            try await Task.sleep(for: .milliseconds(300))
        }
        guard let before = last, let now = Self.sample(), let memory = Self.memory() else {
            throw DisplayError(.internal, "The Mac couldn't measure its load.")
        }
        let load = Self.load(from: before, to: now, memory: memory)
        last = now
        answer = load
        return load
    }

    static func load(from before: Sample, to now: Sample, memory: Double) -> MacLoad {
        // The counters start again at zero after 32 bits; subtracting with overflow stays right.
        let busy = Double(now.busy &- before.busy)
        let idle = Double(now.idle &- before.idle)
        let seconds = max((now.time - before.time) / .seconds(1), 0.001)
        var received = 0.0
        var sent = 0.0
        for (name, traffic) in now.traffic {
            // An interface that just appeared has no earlier count to compare with.
            guard let earlier = before.traffic[name] else { continue }
            received += Double(traffic.received &- earlier.received)
            sent += Double(traffic.sent &- earlier.sent)
        }
        return MacLoad(cpu: busy + idle > 0 ? busy / (busy + idle) : 0, memory: memory, received: received / seconds, sent: sent / seconds)
    }

    static func sample() -> Sample? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks // user, system, idle, nice
        return Sample(time: .now, busy: ticks.0 &+ ticks.1 &+ ticks.3, idle: ticks.2, traffic: traffic())
    }

    /// Memory the way Activity Monitor counts it: apps, wired and compressed, but not cached files.
    static func memory() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let apps = max(0, Double(info.internal_page_count) - Double(info.purgeable_count))
        let pages = apps + Double(info.wire_count) + Double(info.compressor_page_count)
        return min(1, pages * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    /// Ethernet and Wi-Fi. A VPN's own interface would count the same bytes twice.
    private static func traffic() -> [String: Traffic] {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [:] }
        defer { freeifaddrs(pointer) }
        return sequence(first: first, next: { $0.pointee.ifa_next }).reduce(into: [:]) { all, item in
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("en"), item.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = item.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) else { return }
            all[name] = Traffic(received: data.pointee.ifi_ibytes, sent: data.pointee.ifi_obytes)
        }
    }
}
#endif
