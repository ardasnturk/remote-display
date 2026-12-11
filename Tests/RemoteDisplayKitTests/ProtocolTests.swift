import Foundation
import Testing
@testable import RemoteDisplayKit

@Suite struct ProtocolTests {
    @Test func pairingLinkRoundTrips() throws {
        let mac = IdentityKeyPair.generate()
        let payload = PairingPayload(
            name: "Studio", publicKey: mac.publicKey, localAddresses: ["192.168.1.2"], tailscaleAddresses: ["100.64.0.1"],
            magicDNSName: "studio.tail.ts.net", port: 47900, token: "abc", expiresAt: Date().addingTimeInterval(60)
        )
        let url = try #require(payload.url)
        #expect(url.absoluteString.hasPrefix("remotedisplay://pair?d="))
        let parsed = try PairingPayload.parse(url.absoluteString)
        #expect(parsed == payload)
        #expect(parsed.macId == mac.fingerprint)
        #expect(parsed.addresses.map(\.kind) == [.local, .tailscale, .magicDNS])
        #expect(throws: PairingPayload.ParseError.notAPairingLink) { try PairingPayload.parse("https://example.com") }
    }

    @Test func clientMessagesRoundTrip() throws {
        let messages: [ClientMessage] = [
            .listWindows, .listApps, .thumbnail(windowId: 7, maxPixels: 320), .appIcon(bundleId: "com.apple.Safari"),
            .openStream(StreamRequest(target: .window(42), viewWidth: 390, viewHeight: 844, scale: 3, fit: true)),
            .updateStream(StreamUpdate(streamId: 1, viewWidth: 500, quality: .saver)), .closeStream(streamId: 1),
            .requestKeyframe(streamId: 2), .focus(windowId: 9), .launchApp(bundleId: "com.apple.dt.Xcode"),
            .pointer(PointerInput(streamId: 1, action: .down, button: .right, x: 0.5, y: 0.25, clickCount: 2, modifiers: [.command, .shift])),
            .scroll(ScrollInput(streamId: 1, x: 0.1, y: 0.2, dx: 0, dy: -12.5, phase: .changed, momentum: .none)),
            .key(KeyInput(keyCode: MacKey.c, down: true, modifiers: .command)), .text("héllo 👋"), .clipboard("copy"), .ping(1.5),
        ]
        for (index, message) in messages.enumerated() {
            let envelope = ControlEnvelope(message, id: UInt32(index))
            let decoded = try ControlEnvelope<ClientMessage>.decode(try envelope.encoded())
            #expect(decoded == envelope)
        }
    }

    @Test func hostMessagesRoundTrip() throws {
        let window = MacWindow(id: 3, pid: 100, appName: "Safari", bundleId: "com.apple.Safari", title: "Start", frame: Rect(x: 0, y: 25, width: 800, height: 600), isOnScreen: true)
        let messages: [HostMessage] = [
            .status(HostStatus(macName: "Mac", version: "0.1.0", screenRecording: true, accessibility: false)),
            .windows(WindowList(windows: [window], displays: [MacDisplay(id: 1, name: "Built-in", frame: Rect(x: 0, y: 0, width: 1512, height: 982))])),
            .apps([MacApp(bundleId: "com.apple.Safari", name: "Safari", isRunning: true)]),
            .thumbnail(Thumbnail(windowId: 3, jpeg: Data([1, 2, 3]))), .appIcon(AppIcon(bundleId: "x", png: Data([9]))),
            .streamStarted(StreamInfo(streamId: 1, target: .display(1), width: 1920, height: 1080, title: "Display", appName: "")),
            .streamEnded(StreamEnded(streamId: 1, reason: .windowClosed)), .windowsChanged, .clipboard("x"), .pong(2), .ok,
            .error(DisplayError(.accessibilityRequired, "Turn on Accessibility.")),
        ]
        for message in messages {
            let envelope = ControlEnvelope(message, re: 4)
            #expect(try ControlEnvelope<HostMessage>.decode(try envelope.encoded()) == envelope)
        }
    }

    @Test func videoPacketsRoundTrip() throws {
        let key = VideoPacket(streamId: 9, codec: .h264, isKeyframe: true, timestamp: 123_456_789, parameterSets: [Data([0x67, 1, 2]), Data([0x68, 3])], data: Data(repeating: 7, count: 1000))
        let delta = VideoPacket(streamId: 9, codec: .hevc, isKeyframe: false, timestamp: -1, parameterSets: [], data: Data([1]))
        for packet in [Packet.video(key), .video(delta), .control(Data("{}".utf8))] {
            #expect(try Packet.decode(packet.encoded()) == packet)
        }
        #expect(throws: DisplayError.self) { try Packet.decode(Data([0x02, 0, 0])) }
    }

    @Test func hidUsagesMapToMacKeys() {
        #expect(MacKey.keyCode(hidUsage: 0x04) == MacKey.a)
        #expect(MacKey.keyCode(hidUsage: 0x06) == MacKey.c)
        #expect(MacKey.keyCode(hidUsage: 0x28) == MacKey.return)
        #expect(MacKey.keyCode(hidUsage: 0x2A) == MacKey.delete)
        #expect(MacKey.keyCode(hidUsage: 0x52) == MacKey.up)
        #expect(MacKey.keyCode(hidUsage: 0x1E) == 0x12)
        #expect(MacKey.isModifier(hidUsage: 0xE3))
        #expect(MacKey.keyCode(hidUsage: 0x00) == nil)
    }
}

@Suite struct HandshakeTests {
    @Test func pairsAndExchangesEncryptedFrames() async throws {
        let mac = IdentityKeyPair.generate()
        let phone = IdentityKeyPair.generate()
        let (client, server) = MemoryFrameTransport.pair()
        async let accepted = SecureHandshake.respond(over: server, identity: mac, macName: "Mac") { _, hello in
            hello.pairingToken == "secret" ? .accept : .reject(DisplayError(.pairingTokenInvalid, "Wrong token"))
        }
        let hello = ClientHello(mode: .pair, pairingToken: "secret", deviceName: "iPad", platform: "iPadOS", appVersion: "0.1")
        let (channel, serverHello) = try await SecureHandshake.initiate(over: client, identity: phone, macPublicKey: mac.publicKey, hello: hello)
        let peer = try await accepted
        #expect(serverHello.macId == mac.fingerprint)
        #expect(peer.publicKey == phone.publicKey)
        #expect(channel.handshakeHash == peer.channel.handshakeHash)

        try channel.send(Data("hello".utf8))
        try channel.send(Data("again".utf8))
        #expect(try await peer.channel.receive() == Data("hello".utf8))
        #expect(try await peer.channel.receive() == Data("again".utf8))
        try peer.channel.send(Data("back".utf8))
        #expect(try await channel.receive() == Data("back".utf8))
    }

    @Test func rejectsAWrongToken() async throws {
        let mac = IdentityKeyPair.generate()
        let (client, server) = MemoryFrameTransport.pair()
        async let refused: AuthenticatedPeer? = try? SecureHandshake.respond(over: server, identity: mac, macName: "Mac") { _, _ in
            .reject(DisplayError(.pairingTokenInvalid, "Wrong token"))
        }
        let hello = ClientHello(mode: .pair, pairingToken: "nope", deviceName: "iPhone", platform: "iOS", appVersion: "0.1")
        await #expect(throws: HandshakeError.rejected(DisplayError(.pairingTokenInvalid, "Wrong token"))) {
            _ = try await SecureHandshake.initiate(over: client, identity: .generate(), macPublicKey: mac.publicKey, hello: hello)
        }
        #expect(await refused == nil)
    }
}
