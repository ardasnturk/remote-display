import Foundation

/// What a Mac says about itself besides its windows. Parts it doesn't have are nil.
public struct MacHealth: Sendable, Hashable, Codable {
    /// Battery charge, 0…100; nil on a Mac without one.
    public var battery: Int?
    public var onPower: Bool?
    /// Bytes free on the startup disk, rounded to whole gigabytes.
    public var freeDisk: Int64?

    public init(battery: Int? = nil, onPower: Bool? = nil, freeDisk: Int64? = nil) {
        self.battery = battery
        self.onPower = onPower
        self.freeDisk = freeDisk
    }
}

/// How busy a Mac is right now.
public struct MacLoad: Sendable, Hashable, Codable {
    /// Share of all processor cores in use, 0…1.
    public var cpu: Double
    /// Share of the memory in use, 0…1.
    public var memory: Double
    /// Bytes per second over the Mac's network interfaces.
    public var received: Double
    public var sent: Double

    public init(cpu: Double, memory: Double, received: Double, sent: Double) {
        self.cpu = cpu
        self.memory = memory
        self.received = received
        self.sent = sent
    }
}

/// Something the Mac does as a whole.
public enum SystemAction: String, Sendable, Hashable, Codable, CaseIterable {
    case lock, sleep
}

/// The way a connection really goes, whatever was chosen.
public enum ConnectionPath: String, Sendable, Hashable, Codable {
    case local, tailscale
}

/// A Mac that answered: by which way, and how long a round trip takes.
public struct Reach: Sendable, Hashable {
    public var path: ConnectionPath
    public var milliseconds: Double

    public init(path: ConnectionPath, milliseconds: Double) {
        self.path = path
        self.milliseconds = milliseconds
    }
}
