import AppKit
import Foundation
import Testing
import VideoToolbox
@testable import RemoteDisplayKit

/// Talks to Remote Display running on this Mac. Runs only with `RD_PAIRING_URL` set to a fresh
/// pairing link (`scripts/live-test.sh` makes one through the hub).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["RD_PAIRING_URL"] != nil))
struct LiveMacTests {
    @Test func pairsListsAndStreams() async throws {
        let link = try #require(ProcessInfo.processInfo.environment["RD_PAIRING_URL"])
        var pairing = try PairingPayload.parse(link)
        pairing.lan = ["127.0.0.1"]
        let client = try await DisplayClient.pair(pairing, identity: .generate(), device: DeviceInfo(name: "Live test", platform: "macOS", appVersion: "test"))
        defer { client.close() }

        guard case .apps(let apps) = try await client.request(.listApps) else { Issue.record("no apps"); return }
        print("apps:", apps.count, apps.prefix(5).map(\.name))
        #expect(!apps.isEmpty)

        let windows: WindowList
        do {
            guard case .windows(let list) = try await client.request(.listWindows) else { return }
            windows = list
        } catch let error as DisplayError where error.code == .screenRecordingRequired {
            print("Screen Recording is off; streaming not tested.")
            return
        }
        print("windows:", windows.windows.count, windows.windows.prefix(5).map { "\($0.appName): \($0.title)" })
        guard let window = windows.windows.first(where: \.isOnScreen) else { return }

        let packets = PacketCounter()
        guard case .streamStarted(let info) = try await client.request(.openStream(StreamRequest(target: .window(window.id), viewWidth: 1024, viewHeight: 768, scale: 2, fit: false))) else {
            Issue.record("no stream")
            return
        }
        client.onVideo(info.streamId) { packets.add($0) }
        print("stream:", info)
        try await Task.sleep(for: .seconds(2))
        let (count, keyframes, bytes, decoded) = packets.summary
        print("packets:", count, "keyframes:", keyframes, "bytes:", bytes, "decoded:", decoded)
        #expect(keyframes >= 1)
        #expect(decoded >= 1)
        client.send(.closeStream(streamId: info.streamId))

        if ProcessInfo.processInfo.environment["RD_INPUT_TEST"] == "1" {
            try await typesIntoTextEdit(client)
        }
    }

    /// Opens a scratch file in TextEdit, fits its window, clicks, types and saves through Remote
    /// Display, then checks the file and that the window got its size back. Quits TextEdit after, unless it was already open.
    private func typesIntoTextEdit(_ client: DisplayClient) async throws {
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").isEmpty
        let name = "remote-display-\(UUID().uuidString.prefix(8)).txt"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-a", "TextEdit", file.path]
        try open.run()
        open.waitUntilExit()

        var window: MacWindow?
        for _ in 0..<40 where window == nil {
            try await Task.sleep(for: .milliseconds(250))
            if case .windows(let list) = try await client.request(.listWindows) {
                window = list.windows.first { $0.appName == "TextEdit" && $0.title.contains(name) }
            }
        }
        let original = try #require(window, "TextEdit's window didn't show up")
        print("TextEdit window:", original.frame)

        guard case .streamStarted(let info) = try await client.request(.openStream(StreamRequest(target: .window(original.id), viewWidth: 700, viewHeight: 500, scale: 2, fit: true))) else {
            Issue.record("no stream")
            return
        }
        try await Task.sleep(for: .milliseconds(500))
        if case .windows(let list) = try await client.request(.listWindows), let fitted = list.windows.first(where: { $0.id == original.id }) {
            print("fitted:", fitted.frame)
            #expect(abs(fitted.frame.width / fitted.frame.height - 700.0 / 500.0) < 0.05)
        }
        client.send(.pointer(PointerInput(streamId: info.streamId, action: .down, x: 0.5, y: 0.5)))
        client.send(.pointer(PointerInput(streamId: info.streamId, action: .up, x: 0.5, y: 0.5)))
        try await Task.sleep(for: .milliseconds(300))
        client.send(.text("Remote Display ✓"))
        try await Task.sleep(for: .milliseconds(300))
        client.send(.key(KeyInput(keyCode: 0x01, down: true, modifiers: .command)))
        client.send(.key(KeyInput(keyCode: 0x01, down: false, modifiers: .command)))
        try await Task.sleep(for: .seconds(1))
        let saved = try String(contentsOf: file, encoding: .utf8)
        print("saved:", saved)
        #expect(saved.contains("Remote Display ✓"))

        _ = try await client.request(.closeStream(streamId: info.streamId))
        try await Task.sleep(for: .milliseconds(600))
        if case .windows(let list) = try await client.request(.listWindows), let after = list.windows.first(where: { $0.id == original.id }) {
            print("restored:", after.frame)
            // Apps may round a size by a point or two.
            #expect(abs(after.frame.width - original.frame.width) <= 4 && abs(after.frame.height - original.frame.height) <= 4)
        }
        if !wasRunning {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").forEach { $0.forceTerminate() }
        }
    }
}

/// Counts packets and decodes them, to prove the parameter sets and samples are valid.
final class PacketCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var keyframes = 0
    private var bytes = 0
    private var decoded = 0
    private var session: VTDecompressionSession?
    private var format: CMVideoFormatDescription?

    func add(_ packet: VideoPacket) {
        lock.withLock {
            count += 1
            bytes += packet.data.count
            if packet.isKeyframe { keyframes += 1 }
            if !packet.parameterSets.isEmpty, let format = VideoFormat.formatDescription(codec: packet.codec, parameterSets: packet.parameterSets) {
                self.format = format
                var created: VTDecompressionSession?
                VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &created)
                session = created
            }
            guard let session, let format, let sample = VideoFormat.sampleBuffer(packet, format: format) else { return }
            var flags = VTDecodeInfoFlags()
            let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: &flags) { status, _, image, _, _ in
                if status == noErr, image != nil { self.decoded += 1 }
            }
            _ = status
        }
    }

    var summary: (Int, Int, Int, Int) { lock.withLock { (count, keyframes, bytes, decoded) } }
}
