import Foundation
import RemoteDisplayKit

/// A pairing link typed, pasted or opened on a Mac that wants to use another Mac.
public enum PairingLink {
    public enum Problem: Error, Equatable, Sendable {
        /// The text isn't a `remotedisplay://pair` link.
        case notALink
        /// The link's five minutes are over.
        case expired
        /// The link belongs to this Mac: showing it here would mirror the mirror.
        case ownMac
    }

    public static func payload(
        from text: String, ownMacId: String?, allowOwnMac: Bool = false, now: Date = Date()
    ) throws(Problem) -> PairingPayload {
        let payload: PairingPayload
        do {
            payload = try PairingPayload.parse(text)
        } catch {
            throw .notALink
        }
        if payload.isExpired(at: now) { throw .expired }
        if !allowOwnMac, let ownMacId, payload.macId == ownMacId { throw .ownMac }
        return payload
    }
}

extension PairingStore {
    /// The Macs a Mac has paired with to use them, apart from the Mac's own host identity.
    public static let macViewer = PairingStore(defaultsKey: "remoteDisplay.viewer.macs", keychainService: "com.ardasenturk.RemoteDisplay.viewer")
}
