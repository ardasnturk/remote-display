#if os(macOS)
import AppKit
import ScreenCaptureKit
import CoreMedia
import RemoteDisplayKit
import Synchronization

/// One window or display, captured, coded and sent.
///
/// * Frames are skipped before coding while the socket has a backlog, so nothing waits in line.
/// * The bitrate follows the backlog: down quickly, up slowly, never over the quality's limit.
/// * When the picture stops changing, the last frame is coded again at the current rate,
///   so a still window sharpens to full detail.
/// * The window is watched: a new size restarts the encoder, a closed window ends the stream.
final class WindowStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let id: UInt32
    let target: StreamTarget
    private(set) var request: StreamRequest
    private var window: MacWindow?
    /// Where the window was before fitting it to the device; put back when the stream ends.
    private var originalFrame: CGRect?
    private let send: @Sendable (VideoPacket) -> Void
    private let backlog: @Sendable () -> Int
    private let changed: @Sendable (StreamInfo) -> Void
    private let ended: @Sendable (StreamEnded) -> Void

    private let queue = DispatchQueue(label: "remotedisplay.stream", qos: .userInteractive)
    private var stream: SCStream?
    private var encoder: VideoEncoder?
    private var size = CGSize.zero
    /// The captured area in global points, for mapping input.
    private(set) var frame = CGRect.zero
    private struct Image: @unchecked Sendable {
        // The capture framework owns the pixels. Retain them read-only until submitted.
        let buffer: CVPixelBuffer
        let time: CMTime
    }
    private let capture = DispatchQueue(label: "remotedisplay.capture", qos: .userInteractive)
    private let latest = LatestFrame<Image>()
    private let overwritten = Atomic<Int>(0)
    private let geometry = Mutex((frame: CGRect.zero, window: MacWindow?.none))
    private let delivery = Mutex(VideoDelivery())
    private let streamCount: @Sendable () -> Int
    private let stalled: @Sendable () -> Void
    private var pacing: StreamPacing
    private var active = false
    private var needsKeyframe = true
    private var lastBuffer: CVPixelBuffer?
    private var lastFrameAt = Date.distantPast
    private var refinesLeft = 0
    private var timer: DispatchSourceTimer?
    private var ticks = 0
    private var stopped = false

    init(id: UInt32, request: StreamRequest, remote: Bool, streamCount: @escaping @Sendable () -> Int,
         stalled: @escaping @Sendable () -> Void, send: @escaping @Sendable (VideoPacket) -> Void, backlog: @escaping @Sendable () -> Int,
         changed: @escaping @Sendable (StreamInfo) -> Void, ended: @escaping @Sendable (StreamEnded) -> Void) {
        self.id = id
        target = request.target
        self.request = request
        self.send = send
        self.backlog = backlog
        self.changed = changed
        self.ended = ended
        self.streamCount = streamCount
        self.stalled = stalled
        pacing = StreamPacing(request: request, remote: remote, count: streamCount() + 1)
    }

    var info: StreamInfo {
        StreamInfo(streamId: id, target: target, width: Int(size.width), height: Int(size.height),
                   title: window?.displayTitle ?? "Display", appName: window?.appName ?? "")
    }

    // MARK: Starting

    func start() async throws -> StreamInfo {
        let content = try await Catalog.content()
        let filter: SCContentFilter
        switch target {
        case .window(let windowId):
            guard let scWindow = content.windows.first(where: { $0.windowID == windowId }), let app = scWindow.owningApplication else {
                throw DisplayError(.notFound, "The window is gone.")
            }
            var macWindow = MacWindow(id: windowId, pid: app.processID, appName: app.applicationName, bundleId: app.bundleIdentifier,
                                      title: scWindow.title ?? "", frame: Rect(scWindow.frame), isOnScreen: scWindow.isOnScreen)
            if Permissions.accessibility {
                WindowControl.raise(macWindow)
                let before = macWindow.frame.cgRect
                if request.fit, WindowControl.resize(macWindow, to: CGSize(width: request.viewWidth, height: request.viewHeight)) {
                    originalFrame = before
                    try? await Task.sleep(for: .milliseconds(120))
                }
                if let current = WindowControl.currentFrame(windowId: windowId) {
                    macWindow.frame = Rect(current.frame)
                }
            }
            window = macWindow
            frame = macWindow.frame.cgRect
            filter = SCContentFilter(desktopIndependentWindow: scWindow)
        case .display(let displayId):
            guard let display = content.displays.first(where: { $0.displayID == displayId }) ?? content.displays.first else {
                throw DisplayError(.notFound, "The display is gone.")
            }
            frame = display.frame
            filter = SCContentFilter(display: display, excludingApplications: content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }, exceptingWindows: [])
        }
        geometry.withLock { $0 = (frame, window) }
        size = pixelSize(for: frame)
        let configuration = configuration()
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: capture)
            try makeEncoder()
            try await stream.startCapture()
        } catch {
            if let window, let original = originalFrame { WindowControl.setFrame(window, to: original) }
            throw DisplayError(.captureFailed, "The Mac couldn't capture this window: \(error.localizedDescription)")
        }
        return try queue.sync {
            guard !stopped else { throw DisplayError(.captureFailed, "Capture ended while opening.") }
            self.stream = stream
            startTimer()
            return info
        }
    }

    private func configuration() -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = Int(size.width)
        configuration.height = Int(size.height)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(pacing.captureFPS))
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = true
        configuration.queueDepth = 4
        configuration.scalesToFit = true
        configuration.preservesAspectRatio = true
        return configuration
    }

    /// Pixels to code: the window at the Mac's scale, no larger than the view on the device, at most 4K, even sides.
    /// Reserve extra pixels for zoom only when the selected quality allows it.
    private func pixelSize(for frame: CGRect) -> CGSize {
        let macScale = WindowControl.scale(containing: frame)
        var width = frame.width * macScale
        var height = frame.height * macScale
        let zoomRoom: Double = if case .display = target { request.quality == .high ? 2.5 : 1.25 } else { 1 }
        let viewWidth = request.viewWidth * request.scale * zoomRoom
        let viewHeight = request.viewHeight * request.scale * zoomRoom
        if viewWidth > 0, viewHeight > 0 {
            let fit = min(1, viewWidth / width, viewHeight / height)
            // Keep at least the device's pixels when the window is smaller than the view.
            width *= fit
            height *= fit
        }
        let limit = min(1, Double(pacing.longEdge) / max(width, height))
        width *= limit
        height *= limit
        return CGSize(width: max(64, Int(width) & ~1), height: max(64, Int(height) & ~1))
    }

    private func makeEncoder() throws {
        let streamId = id
        let send = self.send
        encoder = try VideoEncoder(width: Int(size.width), height: Int(size.height), fps: pacing.captureFPS, bitrate: pacing.bitrate) { sample in
            if let packet = VideoFormat.packet(from: sample, streamId: streamId) { send(packet) }
        }
        needsKeyframe = true
    }

    // MARK: Frames

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let rawStatus = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: rawStatus) == .complete,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = Image(buffer: buffer, time: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        guard latest.offer(image) else {
            overwritten.add(1, ordering: .relaxed)
            return
        }
        queue.async { [weak self] in
            guard let self, !stopped, let image = latest.take() else { return }
            lastBuffer = image.buffer
            lastFrameAt = Date()
            refinesLeft = 2
            encode(image.buffer, time: image.time)
        }
    }

    /// Start only after the host has registered the stream and sent its size.
    func activate() {
        queue.async { [self] in
            guard !stopped else { return }
            active = true
            if let lastBuffer { encode(lastBuffer, time: CMClockGetTime(CMClockGetHostTimeClock())) }
        }
    }

    func sent(_ stamp: Int64) {
        delivery.withLock { $0.sent(stamp, at: ProcessInfo.processInfo.systemUptime) }
    }

    func received(_ stamp: Int64) {
        delivery.withLock { $0.received(stamp, at: ProcessInfo.processInfo.systemUptime) }
    }

    func resetDelivery() {
        delivery.withLock { $0 = VideoDelivery() }
        requestKeyframe()
    }

    @discardableResult
    private func encode(_ buffer: CVPixelBuffer, time: CMTime) -> Bool {
        guard active, let encoder, CVPixelBufferGetWidth(buffer) == encoder.width, CVPixelBufferGetHeight(buffer) == encoder.height else { return false }
        let previous = pacing.bitrate
        let admit = pacing.admit(bytes: backlog(), delivery: delivery.withLock { $0 }, at: ProcessInfo.processInfo.systemUptime)
        if pacing.bitrate != previous { encoder.setBitrate(pacing.bitrate) }
        guard admit else { return false }
        needsKeyframe = !encoder.encode(buffer, time: time, keyframe: needsKeyframe)
        return !needsKeyframe
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        queue.async { [self] in
            guard !stopped else { return }
            finish(StreamEnded(streamId: id, reason: window == nil ? .failed : .windowClosed, message: error.localizedDescription))
        }
    }

    // MARK: Watching

    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in
            guard let self, !self.stopped else { return }
            self.ticks += 1
            self.refineIfStill()
            if self.ticks % 2 == 0 { self.followWindow() }
            if !self.stopped, self.ticks % 4 == 0 { self.adapt() }
        }
        timer.resume()
        self.timer = timer
    }

    private func refineIfStill() {
        guard refinesLeft > 0 || needsKeyframe, Date().timeIntervalSince(lastFrameAt) > 0.3, let lastBuffer else { return }
        if encode(lastBuffer, time: CMClockGetTime(CMClockGetHostTimeClock())) { refinesLeft = max(0, refinesLeft - 1) }
    }

    private func adapt() {
        let now = ProcessInfo.processInfo.systemUptime
        if delivery.withLock({ $0.stalled(at: now) }) { stalled() }
        let previous = pacing
        pacing.configure(request: request, count: streamCount())
        pacing.tick(at: now, overwritten: overwritten.exchange(0, ordering: .relaxed))
        if previous.longEdge != pacing.longEdge || previous.captureFPS != pacing.captureFPS {
            let newSize = pixelSize(for: frame)
            if newSize != size || previous.captureFPS != pacing.captureFPS { return resize(to: newSize) }
        }
        if previous.bitrate != pacing.bitrate { encoder?.setBitrate(pacing.bitrate) }
    }

    private func followWindow() {
        guard case .window(let windowId) = target else { return }
        guard let current = WindowControl.currentFrame(windowId: windowId) else {
            finish(StreamEnded(streamId: id, reason: .windowClosed))
            return
        }
        frame = current.frame
        window?.frame = Rect(current.frame)
        geometry.withLock { $0 = (frame, window) }
        let newSize = pixelSize(for: current.frame)
        guard abs(newSize.width - size.width) > 2 || abs(newSize.height - size.height) > 2 else { return }
        resize(to: newSize)
    }

    private func resize(to newSize: CGSize) {
        size = newSize
        lastBuffer = nil
        do { try makeEncoder() } catch {
            finish(StreamEnded(streamId: id, reason: .failed, message: error.localizedDescription))
            return
        }
        stream?.updateConfiguration(configuration()) { [weak self] error in
            guard let self, let error else { return }
            queue.async { [self] in finish(StreamEnded(streamId: id, reason: .failed, message: error.localizedDescription)) }
        }
        changed(info)
    }

    // MARK: Requests

    func update(_ update: StreamUpdate) {
        queue.async { [self] in
            guard !stopped else { return }
            let previous = pacing
            if let width = update.viewWidth { request.viewWidth = width }
            if let height = update.viewHeight { request.viewHeight = height }
            if let scale = update.scale { request.scale = scale }
            if let fit = update.fit { request.fit = fit }
            if let fps = update.fps { request.fps = fps }
            if let quality = update.quality { request.quality = quality }
            pacing.configure(request: request, count: streamCount())
            if previous.bitrate != pacing.bitrate { encoder?.setBitrate(pacing.bitrate) }
            if request.fit, let window, update.viewWidth != nil || update.viewHeight != nil, Permissions.accessibility {
                if originalFrame == nil { originalFrame = window.frame.cgRect }
                WindowControl.resize(window, to: CGSize(width: request.viewWidth, height: request.viewHeight))
            } else if update.fit == false, let window, let original = originalFrame, Permissions.accessibility {
                originalFrame = nil
                WindowControl.setFrame(window, to: original)
            }
            let newSize = pixelSize(for: frame)
            if newSize != size || pacing.captureFPS != previous.captureFPS { resize(to: newSize) }
        }
    }

    func requestKeyframe() {
        queue.async { [self] in
            needsKeyframe = true
            if let lastBuffer { encode(lastBuffer, time: CMClockGetTime(CMClockGetHostTimeClock())) }
        }
    }

    /// Where `(x, y)` in the stream (0…1) is on the Mac, in global points.
    func point(x: Double, y: Double) -> CGPoint {
        geometry.withLock { snapshot in
            let frame = snapshot.frame
            return CGPoint(x: frame.minX + min(max(x, 0), 1) * frame.width, y: frame.minY + min(max(y, 0), 1) * frame.height)
        }
    }

    var macWindow: MacWindow? { geometry.withLock { $0.window } }

    func stop() {
        latest.stop()
        queue.async { [self] in finish(nil) }
    }

    private func finish(_ reason: StreamEnded?) {
        guard !stopped else { return }
        stopped = true
        latest.stop()
        timer?.cancel()
        timer = nil
        let stream = self.stream
        self.stream = nil
        encoder = nil
        lastBuffer = nil
        Task { try? await stream?.stopCapture() }
        if reason?.reason != .windowClosed, let window, let original = originalFrame, Permissions.accessibility {
            WindowControl.setFrame(window, to: original)
        }
        originalFrame = nil
        if let reason { ended(reason) }
    }
}
#endif
