import Foundation

public enum DisplayProtocol {
    public static let version = 1
    public static let defaultPort: UInt16 = 47900
    public static let ports: ClosedRange<UInt16> = 47900...47919
    public static let bonjourType = "_remotedisplay._tcp"
}

/// An error both sides understand. Codes are open-ended strings: show unknown ones as they are.
public struct DisplayError: Error, Sendable, Hashable, Codable, CustomStringConvertible {
    public struct Code: RawRepresentable, Sendable, Hashable, Codable, ExpressibleByStringLiteral {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public init(stringLiteral value: String) { rawValue = value }
        public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }
        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }

        public static let unauthorized: Code = "unauthorized"
        public static let protocolMismatch: Code = "protocolMismatch"
        public static let clockSkew: Code = "clockSkew"
        public static let invalidRequest: Code = "invalidRequest"
        public static let pairingTokenInvalid: Code = "pairingTokenInvalid"
        public static let deviceRevoked: Code = "deviceRevoked"
        public static let notFound: Code = "notFound"
        /// Screen Recording is off for Remote Display on the Mac.
        public static let screenRecordingRequired: Code = "screenRecordingRequired"
        /// Accessibility is off for Remote Display on the Mac.
        public static let accessibilityRequired: Code = "accessibilityRequired"
        public static let captureFailed: Code = "captureFailed"
        /// Screen Recording is on, but macOS refuses this running copy of Remote Display, usually
        /// because the app was replaced while it ran. Quitting and opening it again fixes it.
        public static let captureRefused: Code = "captureRefused"
        /// The Mac stayed locked after its password was typed.
        public static let unlockFailed: Code = "unlockFailed"
        public static let `internal`: Code = "internal"
    }

    public var code: Code
    public var message: String

    public init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }

    public var description: String { message }
}

public struct HostAddress: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable {
        case local, tailscale, magicDNS, hint
    }

    /// Numeric addresses supplied as pairing hints can also use the tailnet.
    public static func isTailscaleHost(_ host: String) -> Bool {
        let name = host.lowercased().split(separator: "%").first ?? ""
        if name.hasSuffix(".ts.net") || name.hasPrefix("fd7a:115c:a1e0:") { return true }
        let parts = name.split(separator: ".")
        return parts.count == 4 && parts[0] == "100" && (64...127).contains(Int(parts[1]) ?? -1)
    }

    public var host: String
    public var kind: Kind

    public init(host: String, kind: Kind) {
        self.host = host
        self.kind = kind
    }
}

/// The pairing QR code, `remotedisplay://pair?d=<base64url(JSON)>`. Remote Code hands the
/// same JSON to the phone through its own encrypted channel.
public struct PairingPayload: Sendable, Hashable, Codable {
    public static let scheme = "remotedisplay"
    public static let host = "pair"
    public static let tokenLifetime: TimeInterval = 5 * 60

    public var v: Int
    public var name: String
    /// The Mac's X25519 public key, base64url.
    public var pk: String
    public var lan: [String]
    public var ts: [String]
    public var dns: String?
    public var port: Int
    /// One-time token, base64url.
    public var token: String
    /// Expiry, Unix seconds.
    public var exp: Int

    public init(name: String, publicKey: Data, localAddresses: [String], tailscaleAddresses: [String], magicDNSName: String?, port: Int, token: String, expiresAt: Date) {
        v = 1
        self.name = name
        pk = Base64URL.encode(publicKey)
        lan = localAddresses
        ts = tailscaleAddresses
        dns = magicDNSName
        self.port = port
        self.token = token
        exp = Int(expiresAt.timeIntervalSince1970)
    }

    public var publicKey: Data? { Base64URL.decode(pk) }
    public var macId: String? { publicKey.map(KeyFingerprint.identifier(for:)) }
    public var expiresAt: Date { Date(timeIntervalSince1970: TimeInterval(exp)) }
    public func isExpired(at date: Date = Date()) -> Bool { date >= expiresAt }

    public var addresses: [HostAddress] {
        lan.map { HostAddress(host: $0, kind: .local) } + ts.map { HostAddress(host: $0, kind: .tailscale) }
            + (dns.map { [HostAddress(host: $0, kind: .magicDNS)] } ?? [])
    }

    public var url: URL? {
        guard let json = try? JSONEncoder().encode(self) else { return nil }
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = Self.host
        components.queryItems = [URLQueryItem(name: "d", value: Base64URL.encode(json))]
        return components.url
    }

    public enum ParseError: Error, Sendable, Equatable {
        case notAPairingLink, invalidPayload, unsupportedVersion
    }

    public static func parse(_ string: String) throws -> PairingPayload {
        guard let components = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme == scheme, components.host == host,
              let value = components.queryItems?.first(where: { $0.name == "d" })?.value else { throw ParseError.notAPairingLink }
        guard let data = Base64URL.decode(value) else { throw ParseError.invalidPayload }
        return try decode(data)
    }

    public static func decode(_ data: Data) throws -> PairingPayload {
        guard let payload = try? JSONDecoder().decode(PairingPayload.self, from: data), payload.publicKey?.count == 32 else {
            throw ParseError.invalidPayload
        }
        guard payload.v == 1 else { throw ParseError.unsupportedVersion }
        return payload
    }
}
