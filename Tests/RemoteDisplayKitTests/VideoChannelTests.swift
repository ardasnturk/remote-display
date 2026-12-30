import Foundation
import Network
import Testing
@testable import RemoteDisplayKit

struct VideoChannelTests {
    /// Loopback with real framing and handshakes, including a v1 peer without video support.
    @Test(arguments: [true, false])
    func videoAndControlRemainUsableAfterMediaFailure(dedicated: Bool) async throws {
        let listener = try NWListener(using: .tcp)
        let (incoming, sink) = AsyncStream.makeStream(of: NWConnection.self)
        listener.newConnectionHandler = { connection in sink.yield(connection) }
        listener.start(queue: .global())
        defer { listener.cancel(); sink.finish() }
        let port = try await withTimeout(seconds: 3) {
            while true {
                if case .ready = listener.state, let port = listener.port { return port.rawValue }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        let mac = IdentityKeyPair.generate()
        let device = IdentityKeyPair.generate()
        var paired = PairedMac(id: mac.fingerprint, name: "Test", publicKey: mac.publicKey,
                               addresses: [HostAddress(host: "127.0.0.1", kind: .tailscale)], port: Int(port))
        paired.route = .tailscale // Explicit address only, without Bonjour.
        let server = Task {
            var iterator = incoming.makeAsyncIterator()
            let first = await iterator.next()
            let main = try #require(first)
            try await TCPFrameTransport.ready(main)
            let control = try await SecureHandshake.respond(over: TCPFrameTransport(connection: main), identity: mac,
                                                            macName: "Test", supportsVideoChannel: dedicated) { key, hello in
                #expect(key == device.publicKey)
                #expect(hello.videoSession == nil)
                return .accept
            }
            var video: SecureChannel?
            if dedicated {
                let second = await iterator.next()
                let connection = try #require(second)
                try await TCPFrameTransport.ready(connection)
                let media = try await SecureHandshake.respond(over: TCPFrameTransport(connection: connection), identity: mac,
                                                              macName: "Test") { key, hello in
                    #expect(key == control.publicKey)
                    #expect(hello.videoSession == control.channel.handshakeHash)
                    return .accept
                }
                video = media.channel
            }
            return (control.channel, video)
        }
        defer { server.cancel() }
        let client = try await DisplayClient.connect(to: paired, identity: device,
                                                     device: DeviceInfo(name: "Viewer", platform: "macOS", appVersion: "test"))
        defer { client.close() }
        #expect(client.hasVideoChannel == dedicated)
        let (control, media) = try await server.value
        defer { control.close(); media?.close() }
        let (received, push) = AsyncStream.makeStream(of: Int64.self)
        client.onVideo(1) { push.yield($0.timestamp) }
        let video = VideoPacket(streamId: 1, codec: .h264, isKeyframe: true, timestamp: 101, parameterSets: [], data: Data([1]))
        try (media ?? control).send(Packet.video(video).encoded())
        let first = try await withTimeout(seconds: 2) {
            var iterator = received.makeAsyncIterator()
            return await iterator.next()
        }
        #expect(first == 101)
        if let media {
            let reply = try await withTimeout(seconds: 2) { try await media.receive() }
            let receipt = try DisplayJSON.decode(VideoReceipt.self, from: reply)
            #expect(receipt.streamId == 1)
            #expect(receipt.timestamp == video.timestamp)
            media.close()
        }
        var next = video
        next.timestamp += 1
        try control.send(Packet.video(next).encoded())
        let second = try await withTimeout(seconds: 2) {
            var iterator = received.makeAsyncIterator()
            return await iterator.next()
        }
        #expect(second == 102)
        #expect(!client.isClosed)
        client.send(.ping(2))
        let bytes = try await withTimeout(seconds: 2) { try await control.receive() }
        guard case .control(let json) = try Packet.decode(bytes) else { Issue.record("Expected a control message"); return }
        #expect(try ControlEnvelope<ClientMessage>.decode(json).message == .ping(2))
    }
}
