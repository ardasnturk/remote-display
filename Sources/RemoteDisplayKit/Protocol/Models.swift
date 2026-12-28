import Foundation
import CoreGraphics

public struct Rect: Sendable, Hashable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: CGRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
    }

    public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

/// A window on the Mac, in the order the Mac stacks them (front first).
public struct MacWindow: Sendable, Hashable, Codable, Identifiable {
    public var id: UInt32
    public var pid: Int32
    public var appName: String
    public var bundleId: String?
    public var title: String
    /// Global screen points, origin at the top left of the main display.
    public var frame: Rect
    public var isOnScreen: Bool

    public init(id: UInt32, pid: Int32, appName: String, bundleId: String?, title: String, frame: Rect, isOnScreen: Bool) {
        self.id = id
        self.pid = pid
        self.appName = appName
        self.bundleId = bundleId
        self.title = title
        self.frame = frame
        self.isOnScreen = isOnScreen
    }

    public var displayTitle: String { title.isEmpty ? appName : title }
}

public struct MacDisplay: Sendable, Hashable, Codable, Identifiable {
    public var id: UInt32
    public var name: String
    public var frame: Rect

    public init(id: UInt32, name: String, frame: Rect) {
        self.id = id
        self.name = name
        self.frame = frame
    }
}

public struct WindowList: Sendable, Hashable, Codable {
    public var windows: [MacWindow]
    public var displays: [MacDisplay]

    public init(windows: [MacWindow], displays: [MacDisplay]) {
        self.windows = windows
        self.displays = displays
    }
}

/// An app in the Mac's Applications folders, running or not.
public struct MacApp: Sendable, Hashable, Codable, Identifiable {
    public var bundleId: String
    public var name: String
    public var isRunning: Bool
    public var id: String { bundleId }

    public init(bundleId: String, name: String, isRunning: Bool) {
        self.bundleId = bundleId
        self.name = name
        self.isRunning = isRunning
    }
}

public enum StreamTarget: Sendable, Hashable, Codable {
    case window(UInt32)
    case display(UInt32)

    enum CodingKeys: String, CodingKey { case kind, id }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UInt32.self, forKey: .id)
        switch try container.decode(String.self, forKey: .kind) {
        case "display": self = .display(id)
        default: self = .window(id)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .window(let id):
            try container.encode("window", forKey: .kind)
            try container.encode(id, forKey: .id)
        case .display(let id):
            try container.encode("display", forKey: .kind)
            try container.encode(id, forKey: .id)
        }
    }
}

/// How much the picture may use. `automatic` follows the connection up to 40 Mbps.
public enum PictureQuality: String, Sendable, Hashable, Codable, CaseIterable {
    case automatic, high, balanced, saver

    public var maximumBitrate: Int {
        switch self {
        case .automatic: 40_000_000
        case .high: 30_000_000
        case .balanced: 12_000_000
        case .saver: 4_000_000
        }
    }
}

public struct StreamRequest: Sendable, Hashable, Codable {
    public var target: StreamTarget
    /// The size of the view showing the stream, in points.
    public var viewWidth: Double
    public var viewHeight: Double
    /// Pixels per point on the device.
    public var scale: Double
    /// Resize the Mac window to the view.
    public var fit: Bool
    public var fps: Int
    public var quality: PictureQuality

    public init(target: StreamTarget, viewWidth: Double, viewHeight: Double, scale: Double, fit: Bool, fps: Int = 60, quality: PictureQuality = .automatic) {
        self.target = target
        self.viewWidth = viewWidth
        self.viewHeight = viewHeight
        self.scale = scale
        self.fit = fit
        self.fps = fps
        self.quality = quality
    }
}

public struct StreamUpdate: Sendable, Hashable, Codable {
    public var streamId: UInt32
    public var viewWidth: Double?
    public var viewHeight: Double?
    public var scale: Double?
    public var fit: Bool?
    public var fps: Int?
    public var quality: PictureQuality?

    public init(streamId: UInt32, viewWidth: Double? = nil, viewHeight: Double? = nil, scale: Double? = nil, fit: Bool? = nil, fps: Int? = nil, quality: PictureQuality? = nil) {
        self.streamId = streamId
        self.viewWidth = viewWidth
        self.viewHeight = viewHeight
        self.scale = scale
        self.fit = fit
        self.fps = fps
        self.quality = quality
    }
}

public struct StreamInfo: Sendable, Hashable, Codable {
    public var streamId: UInt32
    public var target: StreamTarget
    /// Encoded size in pixels.
    public var width: Int
    public var height: Int
    public var title: String
    public var appName: String

    public init(streamId: UInt32, target: StreamTarget, width: Int, height: Int, title: String, appName: String) {
        self.streamId = streamId
        self.target = target
        self.width = width
        self.height = height
        self.title = title
        self.appName = appName
    }
}

public struct StreamEnded: Sendable, Hashable, Codable {
    public enum Reason: String, Sendable, Hashable, Codable {
        case closed, windowClosed, failed
    }

    public var streamId: UInt32
    public var reason: Reason
    public var message: String?

    public init(streamId: UInt32, reason: Reason, message: String? = nil) {
        self.streamId = streamId
        self.reason = reason
        self.message = message
    }
}

public struct Modifiers: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let command = Modifiers(rawValue: 1 << 0)
    public static let option = Modifiers(rawValue: 1 << 1)
    public static let control = Modifiers(rawValue: 1 << 2)
    public static let shift = Modifiers(rawValue: 1 << 3)
    public static let function = Modifiers(rawValue: 1 << 4)
    public static let capsLock = Modifiers(rawValue: 1 << 5)
}

public struct PointerInput: Sendable, Hashable, Codable {
    public enum Action: String, Sendable, Hashable, Codable { case move, down, up, drag }
    public enum Button: String, Sendable, Hashable, Codable { case left, right }

    public var streamId: UInt32
    public var action: Action
    public var button: Button
    /// Position in the stream, 0…1 from the top left.
    public var x: Double
    public var y: Double
    public var clickCount: Int
    public var modifiers: Modifiers

    public init(streamId: UInt32, action: Action, button: Button = .left, x: Double, y: Double, clickCount: Int = 1, modifiers: Modifiers = []) {
        self.streamId = streamId
        self.action = action
        self.button = button
        self.x = x
        self.y = y
        self.clickCount = clickCount
        self.modifiers = modifiers
    }
}

public struct ScrollInput: Sendable, Hashable, Codable {
    public enum Phase: String, Sendable, Hashable, Codable { case none, began, changed, ended, cancelled }
    public enum Momentum: String, Sendable, Hashable, Codable { case none, began, changed, ended }

    public var streamId: UInt32
    public var x: Double
    public var y: Double
    /// Points; positive `dy` scrolls the content down (finger moving down).
    public var dx: Double
    public var dy: Double
    public var phase: Phase
    public var momentum: Momentum

    public init(streamId: UInt32, x: Double, y: Double, dx: Double, dy: Double, phase: Phase, momentum: Momentum = .none) {
        self.streamId = streamId
        self.x = x
        self.y = y
        self.dx = dx
        self.dy = dy
        self.phase = phase
        self.momentum = momentum
    }
}

/// A key on the Mac's keyboard (`kVK_*` virtual key code).
public struct KeyInput: Sendable, Hashable, Codable {
    public var keyCode: UInt16
    public var down: Bool
    public var modifiers: Modifiers

    public init(keyCode: UInt16, down: Bool, modifiers: Modifiers = []) {
        self.keyCode = keyCode
        self.down = down
        self.modifiers = modifiers
    }
}

public struct HostStatus: Sendable, Hashable, Codable {
    public var macName: String
    public var version: String
    public var screenRecording: Bool
    public var accessibility: Bool
    /// The Mac's product name, e.g. "MacBook Pro (14-inch, Nov 2024)"; nil from an older Mac app.
    public var model: String?
    public var health: MacHealth?
    /// The `SystemAction`s this Mac takes; nil from an older Mac app, which must not be sent any.
    public var actions: [String]?
    /// The Mac is at its lock screen. A Mac that says so also takes `unlock`; nil from an older Mac app.
    public var locked: Bool?
    /// The Mac answers `load`; nil from an older Mac app, which must not be asked.
    public var reportsLoad: Bool?

    public init(macName: String, version: String, screenRecording: Bool, accessibility: Bool, model: String? = nil,
                health: MacHealth? = nil, actions: [String]? = nil, locked: Bool? = nil, reportsLoad: Bool? = nil) {
        self.reportsLoad = reportsLoad
        self.locked = locked
        self.health = health
        self.actions = actions
        self.macName = macName
        self.version = version
        self.model = model
        self.screenRecording = screenRecording
        self.accessibility = accessibility
    }
}

public struct Thumbnail: Sendable, Hashable, Codable {
    public var windowId: UInt32
    public var jpeg: Data

    public init(windowId: UInt32, jpeg: Data) {
        self.windowId = windowId
        self.jpeg = jpeg
    }
}

public struct AppIcon: Sendable, Hashable, Codable {
    public var bundleId: String
    public var png: Data

    public init(bundleId: String, png: Data) {
        self.bundleId = bundleId
        self.png = png
    }
}
