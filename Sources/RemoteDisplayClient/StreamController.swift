import AVFoundation
import Observation
import RemoteDisplayKit
import Synchronization

/// Shows coded video as it arrives: no buffering, every frame displayed at once.
final class VideoRenderer: @unchecked Sendable {
    let layer = AVSampleBufferDisplayLayer()
    private let renderer: AVSampleBufferVideoRenderer
    private let queue = DispatchQueue(label: "remotedisplay.render", qos: .userInteractive)
    private let pending = Atomic<Int>(0)
    private var format: CMVideoFormatDescription?
    private var lastKeyframeRequest = Date.distantPast
    var needsKeyframe: (@Sendable () -> Void)?
    var firstFrame: (@Sendable () -> Void)?
    private var shownFirstFrame = false

    /// Layers belong to the main thread on the Mac.
    @MainActor init() {
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        renderer = layer.sampleBufferRenderer
    }

    func enqueue(_ packet: VideoPacket) {
        // H.264 deltas depend on earlier frames. After an overload, restart at
        // a keyframe instead of decoding a broken chain or replaying old frames.
        let queued = pending.add(1, ordering: .relaxed).newValue
        if queued > 5 {
            pending.subtract(1, ordering: .relaxed)
            return
        }
        queue.async { [self] in
            defer { pending.subtract(1, ordering: .relaxed) }
            if queued == 5 || renderer.status == .failed || !renderer.isReadyForMoreMediaData {
                renderer.flush()
                format = nil
                if queued == 5 {
                    askForKeyframe()
                    return
                }
            }
            if !packet.parameterSets.isEmpty {
                format = VideoFormat.formatDescription(codec: packet.codec, parameterSets: packet.parameterSets)
            }
            guard let format else {
                askForKeyframe()
                return
            }
            guard let sample = VideoFormat.sampleBuffer(packet, format: format) else {
                self.format = nil
                askForKeyframe()
                return
            }
            renderer.enqueue(sample)
            if !shownFirstFrame {
                shownFirstFrame = true
                firstFrame?()
            }
        }
    }

    private func askForKeyframe() {
        guard Date().timeIntervalSince(lastKeyframeRequest) > 0.5 else { return }
        lastKeyframeRequest = Date()
        needsKeyframe?()
    }

    func reset() {
        queue.async { [self] in
            format = nil
            lastKeyframeRequest = .distantPast
            shownFirstFrame = false
            renderer.flush(removingDisplayedImage: true, completionHandler: nil)
        }
    }
}

/// One Mac window or display shown on this device.
@MainActor @Observable
public final class StreamController {
    public enum State: Equatable {
        case opening
        case live
        case ended(String)
    }

    public let target: StreamTarget
    public private(set) var state: State = .opening
    public private(set) var info: StreamInfo? {
        // The picture's place depends on its size.
        didSet {
            #if os(iOS)
            view?.setNeedsLayout()
            #endif
            infoChanged?()
        }
    }
    public private(set) var showsPicture = false
    let renderer = VideoRenderer()
    @ObservationIgnored let traffic = TrafficCounter()
    #if os(iOS)
    /// The view showing the picture, for zooming from the hold menu.
    @ObservationIgnored weak var view: StreamUIView?
    #endif
    /// Called when the stream's size or title changes, for views that place the picture themselves.
    @ObservationIgnored public var infoChanged: (@MainActor () -> Void)?
    /// The layer the picture is drawn in.
    public var videoLayer: CALayer { renderer.layer }
    private weak var model: DisplayModel?
    private var viewSize = CGSize.zero
    private var scale = 2.0
    private var resizeTask: Task<Void, Never>?
    private var opened = false
    private var opening = false
    private var visible = true
    @ObservationIgnored private var binding: (client: any DisplayConnection, id: UInt32)?
    @ObservationIgnored private var generation = 0

    public init(target: StreamTarget, model: DisplayModel) {
        self.target = target
        self.model = model
        renderer.needsKeyframe = { [weak self] in
            Task { @MainActor in
                guard let self, let id = self.info?.streamId else { return }
                self.model?.send(.requestKeyframe(streamId: id))
            }
        }
        renderer.firstFrame = { [weak self] in
            Task { @MainActor in self?.showsPicture = true }
        }
    }

    deinit {
        // A window can be discarded without a final layout or disappearance callback.
        if let binding {
            binding.client.onVideo(binding.id, nil)
            binding.client.send(.closeStream(streamId: binding.id))
        }
    }

    public func appear() {
        guard !visible else { return }
        visible = true
        viewSizeChanged(viewSize, scale: scale)
    }

    public var streamId: UInt32? { info?.streamId }

    /// Input goes to the other Mac only while the stream is live.
    public var acceptsInput: Bool { state == .live && streamId != nil }

    /// Brings the remote window to the front on its Mac, so typing reaches it.
    public func focusRemote() {
        guard acceptsInput, case .window(let id) = target else { return }
        model?.send(.focus(windowId: id))
    }

    /// The Mac window behind the stream, from the model's list.
    public var window: MacWindow? {
        guard case .window(let id) = target else { return nil }
        return model?.windows.first { $0.id == id }
    }

    public var title: String {
        if let window { return window.displayTitle }
        if case .display(let id) = target { return model?.displays.first { $0.id == id }?.name ?? L("Display") }
        return info?.title ?? ""
    }

    public func viewSizeChanged(_ size: CGSize, scale: Double) {
        guard size.width > 10, size.height > 10 else { return }
        // A new scale alone, from a window moved to another screen, needs a stream of another size too.
        let changed = abs(size.width - viewSize.width) > 1 || abs(size.height - viewSize.height) > 1 || scale != self.scale
        viewSize = size
        self.scale = scale
        guard visible else { return }
        if !opened {
            opened = true
            let token = generation
            Task { [weak self] in
                guard let self, generation == token, visible else { return }
                await open()
            }
        } else if changed, let id = streamId {
            resizeTask?.cancel()
            resizeTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                model?.send(.updateStream(StreamUpdate(streamId: id, viewWidth: viewSize.width, viewHeight: viewSize.height, scale: self.scale)))
            }
        }
    }

    var canResume: Bool {
        guard visible, !opening, binding == nil, case .ended = state else { return false }
        return true
    }

    public func retry() async {
        guard let model, let macID = model.mac?.id, canResume else { return }
        await model.reconnect()
        if canResume, model.mac?.id == macID { await open() }
    }

    public func open() async {
        guard !opening, binding == nil, let model else { return }
        guard let client = model.client else {
            state = .ended(DisplayModel.message(TransportError.closed))
            return
        }
        visible = true
        opening = true
        // Opening sets the picture's size, and the layout that follows must not open the stream again.
        opened = true
        generation += 1
        let generation = generation
        defer { if generation == self.generation { opening = false } }
        state = .opening
        showsPicture = false
        renderer.reset()
        let preferences = model.preferences
        let request = StreamRequest(
            target: target, viewWidth: viewSize.width, viewHeight: viewSize.height, scale: scale,
            fit: preferences.fitWindows && { if case .window = target { true } else { false } }(),
            fps: preferences.fps, quality: preferences.quality
        )
        do {
            guard case .streamStarted(let info) = try await client.request(.openStream(request)) else { throw TransportError.closed }
            // Closed while it was opening: the other Mac still started it, so stop it there.
            guard generation == self.generation, model.client === client, !client.isClosed else {
                client.send(.closeStream(streamId: info.streamId))
                if generation == self.generation { connectionLost() }
                return
            }
            binding = (client, info.streamId)
            self.info = info
            let renderer = self.renderer
            let traffic = self.traffic
            client.onVideo(info.streamId) {
                traffic.add($0)
                renderer.enqueue($0)
            }
            model.streams.add(self, id: info.streamId)
            state = .live
            if request.viewWidth != viewSize.width || request.viewHeight != viewSize.height || request.scale != scale {
                client.send(.updateStream(StreamUpdate(streamId: info.streamId, viewWidth: viewSize.width, viewHeight: viewSize.height, scale: scale)))
            }
        } catch {
            guard generation == self.generation else { return }
            state = .ended(DisplayModel.message(error))
        }
    }

    public func close() {
        visible = false
        opened = false
        if let binding {
            binding.client.send(.closeStream(streamId: binding.id))
            if model?.client === binding.client { model?.streams.remove(binding.id) }
        }
        clearBinding()
    }

    private func clearBinding() {
        generation += 1
        opening = false
        resizeTask?.cancel()
        if let binding { binding.client.onVideo(binding.id, nil) }
        binding = nil
        info = nil
    }

    func ended(_ ended: StreamEnded) {
        clearBinding()
        state = .ended(ended.reason == .windowClosed ? L("The window was closed on the Mac.") : (ended.message ?? L("The stream ended.")))
    }

    func updated(_ info: StreamInfo) {
        self.info = info
    }

    func connectionLost() {
        clearBinding()
        opened = true
        state = .ended(L("The connection to the Mac was lost."))
    }

    func applyPreferences() {
        guard let id = streamId, let preferences = model?.preferences else { return }
        model?.send(.updateStream(StreamUpdate(streamId: id, fps: preferences.fps, quality: preferences.quality)))
    }
}
