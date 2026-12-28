#if os(iOS)
import CoreMedia
import Foundation
import UIKit
import VideoToolbox
import RemoteDisplayKit

/// A pretend Mac inside the app, for trying Remote Display without one (and for App Review).
///
/// It answers the same messages a Mac does: a window list, a desktop, apps, thumbnails and icons.
/// Its streams are real H.264, coded on this device from pictures `DemoContent` draws, so the
/// stream view, the panes, the hold menu and zoom all work as they do with a Mac. Typing goes
/// into the Writer window.
final class DemoConnection: DisplayConnection, @unchecked Sendable {
    static let macId = DemoMac.id

    let mac: PairedMac
    let events: AsyncStream<HostMessage>
    private let pushes: AsyncStream<HostMessage>.Continuation
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "remotedisplay.demo", qos: .userInitiated)
    private var closed = false
    private var handlers: [UInt32: @Sendable (VideoPacket) -> Void] = [:]
    private var streams: [UInt32: Stream] = [:]
    private var nextStream: UInt32 = 1
    /// The window that takes typing: the one touched last.
    private var focused: UInt32?
    private var document = DemoContent.document

    private struct Stream {
        var target: StreamTarget
        var request: StreamRequest
        var points: CGSize
        var pixels: CGSize
        var info: StreamInfo
    }

    init(version: String) {
        mac = PairedMac(id: Self.macId, name: DemoContent.macName, publicKey: Data(count: 32), addresses: [], port: 0)
        (events, pushes) = AsyncStream.makeStream(of: HostMessage.self, bufferingPolicy: .bufferingNewest(64))
        pushes.yield(.status(HostStatus(macName: DemoContent.macName, version: version, screenRecording: true, accessibility: true, model: "MacBook Pro (14-inch, Nov 2024)",
                                          health: MacHealth(battery: 82, onPower: true, freeDisk: 362_000_000_000), reportsLoad: true)))
    }

    var isClosed: Bool { lock.withLock { closed } }

    func close() {
        let wasOpen = lock.withLock {
            defer { closed = true; handlers.removeAll(); streams.removeAll() }
            return !closed
        }
        if wasOpen { pushes.finish() }
    }

    // MARK: Requests

    func request(_ message: ClientMessage, timeout: Double) async throws -> HostMessage {
        guard !isClosed else { throw TransportError.closed }
        switch message {
        case .listWindows:
            return .windows(WindowList(windows: DemoContent.windows.map(\.window), displays: [DemoContent.display]))
        case .listApps:
            return .apps(DemoContent.apps)
        case .thumbnail(let id, let maxPixels):
            guard let window = DemoContent.window(id) else { throw DisplayError(.notFound, "The window is gone.") }
            let text = lock.withLock { document }
            let jpeg = await perform { DemoContent.thumbnail(window, maxPixels: maxPixels, document: text).jpegData(compressionQuality: 0.85) }
            return .thumbnail(Thumbnail(windowId: id, jpeg: jpeg ?? Data()))
        case .appIcon(let bundleId):
            let png = await perform { DemoContent.icon(bundleId).pngData() }
            return .appIcon(AppIcon(bundleId: bundleId, png: png ?? Data()))
        case .openStream(let request):
            return .streamStarted(try open(request))
        case .load:
            return .load(DemoContent.load(at: Date().timeIntervalSinceReferenceDate))
        default:
            send(message)
            return .ok
        }
    }

    private func perform<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    private func open(_ request: StreamRequest) throws -> StreamInfo {
        let (title, appName): (String, String)
        switch request.target {
        case .window(let id):
            guard let window = DemoContent.window(id) else { throw DisplayError(.notFound, "The window is gone.") }
            (title, appName) = (window.window.title, window.window.appName)
        case .display:
            (title, appName) = (DemoContent.display.name, "")
        }
        let (points, pixels) = Self.size(for: request)
        return lock.withLock {
            let id = nextStream
            nextStream += 1
            let info = StreamInfo(streamId: id, target: request.target, width: Int(pixels.width), height: Int(pixels.height), title: title, appName: appName)
            streams[id] = Stream(target: request.target, request: request, points: points, pixels: pixels, info: info)
            if case .window(let window) = request.target { focused = window }
            return info
        }
    }

    /// Like the Mac: a fitted window takes the view's size in points; the picture is the window at
    /// twice its points, no larger than the view's pixels. A desktop keeps room for zooming in.
    static func size(for request: StreamRequest) -> (points: CGSize, pixels: CGSize) {
        var points: CGSize
        var zoomRoom = 1.0
        switch request.target {
        case .window(let id):
            let natural = DemoContent.window(id)?.window.frame.cgRect.size ?? CGSize(width: 900, height: 700)
            points = request.fit && request.viewWidth > 0 && request.viewHeight > 0
                ? CGSize(width: max(360, request.viewWidth), height: max(400, request.viewHeight))
                : natural
        case .display:
            points = DemoContent.display.frame.cgRect.size
            zoomRoom = 2.5
        }
        points = CGSize(width: points.width.rounded(), height: points.height.rounded())
        var width = points.width * 2
        var height = points.height * 2
        if request.viewWidth > 0, request.viewHeight > 0 {
            let fit = min(1, request.viewWidth * request.scale * zoomRoom / width, request.viewHeight * request.scale * zoomRoom / height)
            width *= fit
            height *= fit
        }
        let limit = min(1, 3840 / max(width, height))
        width *= limit
        height *= limit
        return (points, CGSize(width: max(64, Int(width) & ~1), height: max(64, Int(height) & ~1)))
    }

    // MARK: Input and stream changes

    func send(_ message: ClientMessage) {
        switch message {
        case .requestKeyframe(let id):
            sendFrame(id)
        case .closeStream(let id):
            lock.withLock { streams[id] = nil; handlers[id] = nil }
        case .updateStream(let update):
            updateStream(update)
        case .focus(let window):
            lock.withLock { focused = window }
        case .pointer(let input) where input.action == .down:
            lock.withLock {
                if case .window(let window) = streams[input.streamId]?.target { focused = window }
            }
        case .text(let text):
            type { $0.append(text) }
        case .key(let key) where key.down && key.modifiers.subtracting([.shift, .capsLock]).isEmpty:
            switch key.keyCode {
            case MacKey.delete: type { if !$0.isEmpty { $0.removeLast() } }
            case MacKey.return: type { $0.append("\n") }
            default: break
            }
        default:
            break
        }
    }

    private func updateStream(_ update: StreamUpdate) {
        let changed: StreamInfo? = lock.withLock {
            guard var stream = streams[update.streamId] else { return nil }
            if let width = update.viewWidth { stream.request.viewWidth = width }
            if let height = update.viewHeight { stream.request.viewHeight = height }
            if let scale = update.scale { stream.request.scale = scale }
            if let fit = update.fit { stream.request.fit = fit }
            let (points, pixels) = Self.size(for: stream.request)
            guard points != stream.points || pixels != stream.pixels else { return nil }
            stream.points = points
            stream.pixels = pixels
            stream.info.width = Int(pixels.width)
            stream.info.height = Int(pixels.height)
            streams[update.streamId] = stream
            return stream.info
        }
        guard let changed else { return }
        pushes.yield(.streamUpdated(changed))
        sendFrame(update.streamId)
    }

    /// Typing reaches the Writer window when it was touched last.
    private func type(_ edit: (inout String) -> Void) {
        let ids: [UInt32] = lock.withLock {
            guard focused == DemoContent.writerId else { return [] }
            edit(&document)
            return streams.filter { $0.value.target == .window(DemoContent.writerId) || $0.value.target == .display(DemoContent.display.id) }.map(\.key)
        }
        ids.forEach(sendFrame)
    }

    // MARK: Video

    func onVideo(_ streamId: UInt32, _ handler: (@Sendable (VideoPacket) -> Void)?) {
        lock.withLock { handlers[streamId] = handler }
        if handler != nil { sendFrame(streamId) }
    }

    /// Draws the stream's picture, codes it as one H.264 keyframe and hands it to the stream.
    private func sendFrame(_ streamId: UInt32) {
        guard let (stream, text) = lock.withLock({ streams[streamId].map { ($0, document) } }) else { return }
        queue.async { [self] in
            let image = DemoContent.picture(stream.target, points: stream.points, pixels: stream.pixels, document: text)
            guard let cgImage = image.cgImage,
                  let packet = DemoEncoder.keyframe(cgImage, streamId: streamId),
                  let handler = lock.withLock({ handlers[streamId] }) else { return }
            handler(packet)
        }
    }
}

/// Codes one picture as an H.264 keyframe, with its parameter sets.
enum DemoEncoder {
    static func keyframe(_ image: CGImage, streamId: UInt32) -> VideoPacket? {
        let width = image.width
        let height = image.height
        guard let buffer = pixelBuffer(image) else { return nil }
        var session: VTCompressionSession?
        guard VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil, imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session
        ) == noErr, let session else { return nil }
        defer { VTCompressionSessionInvalidate(session) }
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: false,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_High_AutoLevel,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_Quality: 0.95,
            kVTCompressionPropertyKey_AverageBitRate: 40_000_000,
        ]
        for (key, value) in properties {
            VTSessionSetProperty(session, key: key, value: value as CFTypeRef)
        }
        let result = Result()
        let time = CMTime(seconds: CACurrentMediaTime(), preferredTimescale: 1_000_000)
        VTCompressionSessionEncodeFrame(
            session, imageBuffer: buffer, presentationTimeStamp: time, duration: .invalid,
            frameProperties: [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary, infoFlagsOut: nil
        ) { status, _, sample in
            guard status == noErr, let sample else { return }
            result.packet = VideoFormat.packet(from: sample, streamId: streamId)
        }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        return result.packet
    }

    private final class Result: @unchecked Sendable {
        var packet: VideoPacket?
    }

    private static func pixelBuffer(_ image: CGImage) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferCGImageCompatibilityKey: true]
        guard CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer) == kCVReturnSuccess,
              let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return buffer
    }
}
#endif
