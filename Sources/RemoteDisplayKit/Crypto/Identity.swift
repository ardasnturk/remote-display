import Foundation
import Synchronization
import CryptoKit
import Security

/// A long-term X25519 identity key pair. The Mac has one, every iPhone and iPad has one.
/// Public keys are exchanged once when pairing and pinned afterwards.
public struct IdentityKeyPair: Sendable, Hashable {
    public let rawPrivateKey: Data
    public let publicKey: Data

    public init(rawPrivateKey: Data) throws {
        let key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: rawPrivateKey)
        self.rawPrivateKey = key.rawRepresentation
        publicKey = key.publicKey.rawRepresentation
    }

    public static func generate() -> IdentityKeyPair {
        let key = Curve25519.KeyAgreement.PrivateKey()
        guard let pair = try? IdentityKeyPair(rawPrivateKey: key.rawRepresentation) else {
            preconditionFailure("CryptoKit produced an invalid Curve25519 key")
        }
        return pair
    }

    public var fingerprint: String { KeyFingerprint.identifier(for: publicKey) }
}

public enum KeyFingerprint {
    /// `base64url(SHA-256(publicKey)[0..<16])`: the Mac ID and device ID.
    public static func identifier(for publicKey: Data) -> String {
        Base64URL.encode(Data(SHA256.hash(data: publicKey).prefix(16)))
    }
}

public protocol IdentityStore: Sendable {
    func loadOrCreateIdentity() throws -> IdentityKeyPair
    func deleteIdentity() throws
}

public final class InMemoryIdentityStore: IdentityStore {
    private let identity: Mutex<IdentityKeyPair?>

    public init(identity: IdentityKeyPair? = nil) {
        self.identity = Mutex(identity)
    }

    public func loadOrCreateIdentity() throws -> IdentityKeyPair {
        identity.withLock { stored in
            if let stored { return stored }
            let created = IdentityKeyPair.generate()
            stored = created
            return created
        }
    }

    public func deleteIdentity() throws {
        identity.withLock { $0 = nil }
    }
}

/// Keeps the private key as a generic-password item: this device only, after first unlock.
public struct KeychainIdentityStore: IdentityStore {
    public let service: String
    public let account: String

    public init(service: String, account: String = "identity.x25519") {
        self.service = service
        self.account = account
    }

    public enum KeychainError: Error, Sendable, Equatable {
        case unexpectedStatus(Int32)
        case invalidData
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public func loadOrCreateIdentity() throws -> IdentityKeyPair {
        if let existing = try load() { return existing }
        let identity = IdentityKeyPair.generate()
        var attributes = baseQuery
        attributes[kSecValueData as String] = identity.rawPrivateKey
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        attributes[kSecAttrSynchronizable as String] = kCFBooleanFalse
        attributes[kSecAttrLabel as String] = "Remote Display identity key"
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem, let existing = try load() { return existing }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        return identity
    }

    public func deleteIdentity() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError.unexpectedStatus(status) }
    }

    private func load() throws -> IdentityKeyPair? {
        var query = baseQuery
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let data = result as? Data else { throw KeychainError.invalidData }
        return try IdentityKeyPair(rawPrivateKey: data)
    }
}
