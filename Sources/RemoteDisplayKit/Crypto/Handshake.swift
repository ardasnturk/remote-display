import Foundation

/// Handshake message 1's payload, encrypted to the Mac's static key.
public struct ClientHello: Sendable, Hashable, Codable {
    public enum Mode: String, Sendable, Hashable, Codable {
        /// First contact: `pairingToken` is the one-time token from the QR code or from Remote Code.
        case pair
        /// An already paired device.
        case connect
    }

    public var protocolVersion: Int
    public var mode: Mode
    public var pairingToken: String?
    public var deviceName: String
    public var platform: String
    public var appVersion: String
    public var timestamp: Date
    /// A second, independently authenticated connection for an existing session.
    public var videoSession: Data?

    public init(mode: Mode, pairingToken: String? = nil, deviceName: String, platform: String, appVersion: String, timestamp: Date = Date()) {
        protocolVersion = DisplayProtocol.version
        self.mode = mode
        self.pairingToken = pairingToken
        self.deviceName = deviceName
        self.platform = platform
        self.appVersion = appVersion
        self.timestamp = timestamp
    }
}

/// Handshake message 2's payload.
public struct ServerHello: Sendable, Hashable, Codable {
    public var protocolVersion: Int
    public var accepted: Bool
    public var macName: String
    public var macId: String
    public var serverTime: Date
    public var supportsVideoChannel: Bool?
    public var error: DisplayError?

    public init(accepted: Bool, macName: String, macId: String, serverTime: Date = Date(), error: DisplayError? = nil) {
        protocolVersion = DisplayProtocol.version
        self.accepted = accepted
        self.macName = macName
        self.macId = macId
        self.serverTime = serverTime
        self.error = error
    }
}

public enum HandshakeDecision: Sendable {
    case accept
    case reject(DisplayError)
}

public struct AuthenticatedPeer: Sendable {
    public let channel: SecureChannel
    public let publicKey: Data
    public let deviceId: String
    public let hello: ClientHello
}

public enum HandshakeError: Error, Sendable, Equatable, CustomStringConvertible {
    case rejected(DisplayError)
    case clockSkew(seconds: Int)
    case malformed
    case timedOut

    public var description: String {
        switch self {
        case .rejected(let error): error.message
        case .clockSkew(let seconds): "Clocks differ by \(seconds) seconds. Turn on automatic date and time on both devices."
        case .malformed: "Invalid handshake message."
        case .timedOut: "The Mac didn't answer in time."
        }
    }
}

/// `Noise_IK_25519_ChaChaPoly_SHA256`: the iPhone or iPad knows the Mac's key from pairing, the
/// Mac learns the device's key in message 1 and checks it (pairing token or a paired key).
public enum SecureHandshake {
    static let prologue = Data("Remote Display handshake v1".utf8)
    public static let maximumClockSkew: TimeInterval = 300
    public static let timeout: Double = 10

    /// iPhone/iPad side.
    public static func initiate(
        over transport: any FrameTransport, identity: IdentityKeyPair, macPublicKey: Data, hello: ClientHello
    ) async throws -> (channel: SecureChannel, server: ServerHello) {
        var initiator = try NoiseIKInitiator(staticPrivateKey: identity.rawPrivateKey, remoteStaticKey: macPublicKey, prologue: prologue)
        let message1 = try initiator.writeMessage1(payload: try DisplayJSON.encode(hello))
        transport.send(Data([FrameType.handshakeInit.rawValue]) + message1)
        let frame: Data
        do {
            frame = try await withTimeout(seconds: timeout) { try await transport.receive() }
        } catch is TimeoutError {
            transport.close()
            throw HandshakeError.timedOut
        }
        guard frame.first == FrameType.handshakeResponse.rawValue else {
            transport.close()
            throw HandshakeError.malformed
        }
        let (payload, keys) = try initiator.readMessage2(Data(frame.dropFirst()))
        guard let server = try? DisplayJSON.decode(ServerHello.self, from: payload) else {
            transport.close()
            throw HandshakeError.malformed
        }
        guard server.accepted else {
            transport.close()
            throw HandshakeError.rejected(server.error ?? DisplayError(.unauthorized, "The Mac refused the connection."))
        }
        let skew = server.serverTime.timeIntervalSinceNow
        guard abs(skew) <= maximumClockSkew else {
            transport.close()
            throw HandshakeError.clockSkew(seconds: Int(skew))
        }
        return (SecureChannel(transport: transport, keys: keys), server)
    }

    /// Mac side: reads message 1, asks `authorize`, answers with message 2.
    public static func respond(
        over transport: any FrameTransport, identity: IdentityKeyPair, macName: String, supportsVideoChannel: Bool = false,
        authorize: @Sendable (_ publicKey: Data, _ hello: ClientHello) async -> HandshakeDecision
    ) async throws -> AuthenticatedPeer {
        let frame: Data
        do {
            frame = try await withTimeout(seconds: timeout) { try await transport.receive() }
        } catch {
            transport.close()
            throw HandshakeError.timedOut
        }
        guard frame.first == FrameType.handshakeInit.rawValue else {
            transport.close()
            throw HandshakeError.malformed
        }
        var responder = try NoiseIKResponder(staticPrivateKey: identity.rawPrivateKey, prologue: prologue)
        let remoteStatic: Data
        let helloData: Data
        do {
            (remoteStatic, helloData) = try responder.readMessage1(Data(frame.dropFirst()))
        } catch {
            // A device that pinned another key, or an attacker: there's no safe way to answer.
            transport.close()
            throw HandshakeError.malformed
        }

        let decision: HandshakeDecision
        let hello = try? DisplayJSON.decode(ClientHello.self, from: helloData)
        if let hello {
            if hello.protocolVersion != DisplayProtocol.version {
                decision = .reject(DisplayError(.protocolMismatch, "The Mac and this device run different versions of Remote Display. Update both."))
            } else if abs(hello.timestamp.timeIntervalSinceNow) > maximumClockSkew {
                decision = .reject(DisplayError(.clockSkew, "The clocks of the Mac and this device differ. Turn on automatic date and time on both."))
            } else {
                decision = await authorize(remoteStatic, hello)
            }
        } else {
            decision = .reject(DisplayError(.invalidRequest, "Invalid handshake."))
        }

        var accepted = false
        var error: DisplayError?
        switch decision {
        case .accept: accepted = true
        case .reject(let reason): error = reason
        }
        var reply = ServerHello(accepted: accepted, macName: macName, macId: identity.fingerprint, error: error)
        if supportsVideoChannel { reply.supportsVideoChannel = true }
        let (message2, keys) = try responder.writeMessage2(payload: try DisplayJSON.encode(reply))
        transport.send(Data([FrameType.handshakeResponse.rawValue]) + message2)
        guard accepted, let hello else {
            try? await Task.sleep(for: .milliseconds(200))
            transport.close()
            throw HandshakeError.rejected(error ?? DisplayError(.unauthorized, "Rejected"))
        }
        return AuthenticatedPeer(
            channel: SecureChannel(transport: transport, keys: keys), publicKey: remoteStatic,
            deviceId: KeyFingerprint.identifier(for: remoteStatic), hello: hello
        )
    }
}
