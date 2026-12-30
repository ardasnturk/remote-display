import Foundation

/// iPhone/iPad → Mac.
public enum ClientMessage: Sendable, Hashable {
    case listWindows
    case listApps
    case thumbnail(windowId: UInt32, maxPixels: Int)
    case appIcon(bundleId: String)
    case openStream(StreamRequest)
    case updateStream(StreamUpdate)
    case closeStream(streamId: UInt32)
    case requestKeyframe(streamId: UInt32)
    case focus(windowId: UInt32)
    case launchApp(bundleId: String)
    case pointer(PointerInput)
    case scroll(ScrollInput)
    case key(KeyInput)
    case text(String)
    case clipboard(String)
    case ping(Double)
    /// Only for a Mac that lists the action in its status.
    case system(SystemAction)
    /// The Mac's password, for its lock screen. Only for a Mac whose status says whether it's locked.
    case unlock(password: String)
    /// How busy the Mac is. Only for a Mac whose status says it reports that.
    case load
}

/// Mac → iPhone/iPad.
public enum HostMessage: Sendable, Hashable {
    case status(HostStatus)
    case windows(WindowList)
    case apps([MacApp])
    case thumbnail(Thumbnail)
    case appIcon(AppIcon)
    case load(MacLoad)
    case streamStarted(StreamInfo)
    case streamUpdated(StreamInfo)
    case streamEnded(StreamEnded)
    /// Windows opened, closed or moved; ask again with `listWindows`.
    case windowsChanged
    case clipboard(String)
    case pong(Double)
    case ok
    case error(DisplayError)
}

/// `{ "type": …, "id"?: …, "re"?: …, "payload"?: … }`. `id` asks for an answer, which carries it as `re`.
public struct ControlEnvelope<Message: Sendable & Hashable>: Sendable, Hashable {
    public var message: Message
    public var id: UInt32?
    public var re: UInt32?

    public init(_ message: Message, id: UInt32? = nil, re: UInt32? = nil) {
        self.message = message
        self.id = id
        self.re = re
    }
}

private struct Header: Codable {
    var type: String
    var id: UInt32?
    var re: UInt32?
}

private struct Body<P: Codable>: Codable {
    var type: String
    var id: UInt32?
    var re: UInt32?
    var payload: P
}

private struct Value<T: Codable>: Codable {
    var value: T
}

private struct WindowRef: Codable {
    var windowId: UInt32
    var maxPixels: Int?
}

private struct StreamRef: Codable {
    var streamId: UInt32
}

private struct BundleRef: Codable {
    var bundleId: String
}

private func encode<P: Codable>(_ type: String, _ id: UInt32?, _ re: UInt32?, _ payload: P) throws -> Data {
    try DisplayJSON.encode(Body(type: type, id: id, re: re, payload: payload))
}

private func payload<P: Codable>(_ type: P.Type, _ data: Data) throws -> P {
    try DisplayJSON.decode(Body<P>.self, from: data).payload
}

private struct Empty: Codable {}

extension ControlEnvelope where Message == ClientMessage {
    public func encoded() throws -> Data {
        switch message {
        case .listWindows: try encode("listWindows", id, re, Empty())
        case .listApps: try encode("listApps", id, re, Empty())
        case .thumbnail(let window, let size): try encode("thumbnail", id, re, WindowRef(windowId: window, maxPixels: size))
        case .appIcon(let bundle): try encode("appIcon", id, re, BundleRef(bundleId: bundle))
        case .openStream(let request): try encode("openStream", id, re, request)
        case .updateStream(let update): try encode("updateStream", id, re, update)
        case .closeStream(let stream): try encode("closeStream", id, re, StreamRef(streamId: stream))
        case .requestKeyframe(let stream): try encode("requestKeyframe", id, re, StreamRef(streamId: stream))
        case .focus(let window): try encode("focus", id, re, WindowRef(windowId: window))
        case .launchApp(let bundle): try encode("launchApp", id, re, BundleRef(bundleId: bundle))
        case .pointer(let input): try encode("pointer", id, re, input)
        case .scroll(let input): try encode("scroll", id, re, input)
        case .key(let input): try encode("key", id, re, input)
        case .text(let text): try encode("text", id, re, Value(value: text))
        case .clipboard(let text): try encode("clipboard", id, re, Value(value: text))
        case .ping(let time): try encode("ping", id, re, Value(value: time))
        case .system(let action): try encode("system", id, re, Value(value: action))
        case .unlock(let password): try encode("unlock", id, re, Value(value: password))
        case .load: try encode("load", id, re, Empty())
        }
    }

    public static func decode(_ data: Data) throws -> Self {
        let header = try DisplayJSON.decode(Header.self, from: data)
        let message: ClientMessage
        switch header.type {
        case "listWindows": message = .listWindows
        case "listApps": message = .listApps
        case "thumbnail":
            let ref = try payload(WindowRef.self, data)
            message = .thumbnail(windowId: ref.windowId, maxPixels: ref.maxPixels ?? 480)
        case "appIcon": message = .appIcon(bundleId: try payload(BundleRef.self, data).bundleId)
        case "openStream": message = .openStream(try payload(StreamRequest.self, data))
        case "updateStream": message = .updateStream(try payload(StreamUpdate.self, data))
        case "closeStream": message = .closeStream(streamId: try payload(StreamRef.self, data).streamId)
        case "requestKeyframe": message = .requestKeyframe(streamId: try payload(StreamRef.self, data).streamId)
        case "focus": message = .focus(windowId: try payload(WindowRef.self, data).windowId)
        case "launchApp": message = .launchApp(bundleId: try payload(BundleRef.self, data).bundleId)
        case "pointer": message = .pointer(try payload(PointerInput.self, data))
        case "scroll": message = .scroll(try payload(ScrollInput.self, data))
        case "key": message = .key(try payload(KeyInput.self, data))
        case "text": message = .text(try payload(Value<String>.self, data).value)
        case "clipboard": message = .clipboard(try payload(Value<String>.self, data).value)
        case "ping": message = .ping(try payload(Value<Double>.self, data).value)
        case "system": message = .system(try payload(Value<SystemAction>.self, data).value)
        case "unlock": message = .unlock(password: try payload(Value<String>.self, data).value)
        case "load": message = .load
        default: throw DisplayError(.invalidRequest, "Unknown message \(header.type).")
        }
        return Self(message, id: header.id, re: header.re)
    }
}

extension ControlEnvelope where Message == HostMessage {
    public func encoded() throws -> Data {
        switch message {
        case .status(let status): try encode("status", id, re, status)
        case .windows(let list): try encode("windows", id, re, list)
        case .apps(let apps): try encode("apps", id, re, apps)
        case .thumbnail(let thumbnail): try encode("thumbnail", id, re, thumbnail)
        case .appIcon(let icon): try encode("appIcon", id, re, icon)
        case .load(let load): try encode("load", id, re, load)
        case .streamStarted(let info): try encode("streamStarted", id, re, info)
        case .streamUpdated(let info): try encode("streamUpdated", id, re, info)
        case .streamEnded(let ended): try encode("streamEnded", id, re, ended)
        case .windowsChanged: try encode("windowsChanged", id, re, Empty())
        case .clipboard(let text): try encode("clipboard", id, re, Value(value: text))
        case .pong(let time): try encode("pong", id, re, Value(value: time))
        case .ok: try encode("ok", id, re, Empty())
        case .error(let error): try encode("error", id, re, error)
        }
    }

    public static func decode(_ data: Data) throws -> Self {
        let header = try DisplayJSON.decode(Header.self, from: data)
        let message: HostMessage
        switch header.type {
        case "status": message = .status(try payload(HostStatus.self, data))
        case "windows": message = .windows(try payload(WindowList.self, data))
        case "apps": message = .apps(try payload([MacApp].self, data))
        case "thumbnail": message = .thumbnail(try payload(Thumbnail.self, data))
        case "appIcon": message = .appIcon(try payload(AppIcon.self, data))
        case "load": message = .load(try payload(MacLoad.self, data))
        case "streamStarted": message = .streamStarted(try payload(StreamInfo.self, data))
        case "streamUpdated": message = .streamUpdated(try payload(StreamInfo.self, data))
        case "streamEnded": message = .streamEnded(try payload(StreamEnded.self, data))
        case "windowsChanged": message = .windowsChanged
        case "clipboard": message = .clipboard(try payload(Value<String>.self, data).value)
        case "pong": message = .pong(try payload(Value<Double>.self, data).value)
        case "ok": message = .ok
        case "error": message = .error(try payload(DisplayError.self, data))
        default: message = .error(DisplayError(.invalidRequest, "Unknown message \(header.type)."))
        }
        return Self(message, id: header.id, re: header.re)
    }
}

/// The only upstream message on the optional video connection.
public struct VideoReceipt: Codable, Sendable {
    public let streamId: UInt32
    public let timestamp: Int64

    public init(_ packet: VideoPacket) {
        streamId = packet.streamId
        timestamp = packet.timestamp
    }
}

/// A coded video frame. Parameter sets come with every keyframe.
public struct VideoPacket: Sendable, Hashable {
    public enum Codec: UInt8, Sendable { case h264 = 1, hevc = 2 }

    public var streamId: UInt32
    public var codec: Codec
    public var isKeyframe: Bool
    /// Capture time, microseconds.
    public var timestamp: Int64
    /// SPS and PPS (H.264) or VPS, SPS and PPS (HEVC), without start codes.
    public var parameterSets: [Data]
    /// Length-prefixed (4 bytes) NAL units, as VideoToolbox writes them.
    public var data: Data

    public init(streamId: UInt32, codec: Codec, isKeyframe: Bool, timestamp: Int64, parameterSets: [Data], data: Data) {
        self.streamId = streamId
        self.codec = codec
        self.isKeyframe = isKeyframe
        self.timestamp = timestamp
        self.parameterSets = parameterSets
        self.data = data
    }
}

/// What travels inside one encrypted frame: `kind (1) ‖ body`.
public enum Packet: Sendable, Hashable {
    case control(Data)
    case video(VideoPacket)

    enum Kind: UInt8 {
        case control = 0x01
        case video = 0x02
    }

    public func encoded() -> Data {
        switch self {
        case .control(let json):
            var data = Data([Kind.control.rawValue])
            data.append(json)
            return data
        case .video(let video):
            var data = Data([Kind.video.rawValue])
            data.appendBigEndian(video.streamId)
            data.append(video.codec.rawValue)
            data.append((video.isKeyframe ? 1 : 0) | (video.parameterSets.isEmpty ? 0 : 2))
            data.appendBigEndian(UInt64(bitPattern: video.timestamp))
            if !video.parameterSets.isEmpty {
                data.append(UInt8(video.parameterSets.count))
                for set in video.parameterSets {
                    data.appendBigEndian(UInt16(set.count))
                    data.append(set)
                }
            }
            data.append(video.data)
            return data
        }
    }

    public static func decode(_ data: Data) throws -> Packet {
        var reader = ByteReader(data)
        guard let kind = Kind(rawValue: try reader.byte()) else { throw DisplayError(.invalidRequest, "Unknown packet.") }
        switch kind {
        case .control:
            return .control(reader.rest())
        case .video:
            let stream = try reader.uint32()
            guard let codec = VideoPacket.Codec(rawValue: try reader.byte()) else { throw DisplayError(.invalidRequest, "Unknown codec.") }
            let flags = try reader.byte()
            let timestamp = Int64(bitPattern: try reader.uint64())
            var sets: [Data] = []
            if flags & 2 != 0 {
                let count = Int(try reader.byte())
                for _ in 0..<count {
                    sets.append(try reader.bytes(Int(try reader.uint16())))
                }
            }
            return .video(VideoPacket(streamId: stream, codec: codec, isKeyframe: flags & 1 != 0, timestamp: timestamp, parameterSets: sets, data: reader.rest()))
        }
    }
}

extension Data {
    mutating func appendBigEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}

struct ByteReader {
    private let data: Data
    private var offset: Int

    init(_ data: Data) {
        self.data = Data(data)
        offset = 0
    }

    mutating func bytes(_ count: Int) throws -> Data {
        guard count >= 0, offset + count <= data.count else { throw DisplayError(.invalidRequest, "Truncated packet.") }
        defer { offset += count }
        return data.subdata(in: offset..<offset + count)
    }

    mutating func byte() throws -> UInt8 { try bytes(1)[0] }
    mutating func uint16() throws -> UInt16 { try integer() }
    mutating func uint32() throws -> UInt32 { try integer() }
    mutating func uint64() throws -> UInt64 { try integer() }

    private mutating func integer<T: FixedWidthInteger>() throws -> T {
        try bytes(MemoryLayout<T>.size).reduce(T(0)) { ($0 << 8) | T($1) }
    }

    mutating func rest() -> Data {
        defer { offset = data.count }
        return data.subdata(in: offset..<data.count)
    }
}
