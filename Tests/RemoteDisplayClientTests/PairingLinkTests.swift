import Foundation
import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@Suite struct PairingLinkTests {
    let mac = IdentityKeyPair.generate()
    let expiry = Date(timeIntervalSince1970: 2_000_000_000)

    var payload: PairingPayload {
        PairingPayload(name: "Mac mini", publicKey: mac.publicKey, localAddresses: ["192.168.1.20"], tailscaleAddresses: [],
                       magicDNSName: nil, port: 47900, token: "token", expiresAt: expiry)
    }

    var link: String { payload.url!.absoluteString }
    var before: Date { expiry.addingTimeInterval(-60) }

    @Test func readsALinkWithSpacesAroundIt() throws {
        let read = try PairingLink.payload(from: "  \(link)\n", ownMacId: nil, now: before)
        #expect(read == payload)
    }

    @Test func refusesTextThatIsNotALink() {
        #expect(throws: PairingLink.Problem.notALink) { try PairingLink.payload(from: "hello", ownMacId: nil, now: before) }
    }

    @Test func refusesAnExpiredLink() {
        #expect(throws: PairingLink.Problem.expired) {
            try PairingLink.payload(from: link, ownMacId: nil, now: expiry.addingTimeInterval(1))
        }
    }

    @Test func refusesThisMacsOwnLink() {
        #expect(throws: PairingLink.Problem.ownMac) { try PairingLink.payload(from: link, ownMacId: mac.fingerprint, now: before) }
    }

    @Test func readsThisMacsOwnLinkWhenAllowed() throws {
        let read = try PairingLink.payload(from: link, ownMacId: mac.fingerprint, allowOwnMac: true, now: before)
        #expect(read.macId == mac.fingerprint)
    }

    @Test func viewerStoreIsSeparateFromTheHostAndTheIPhone() {
        #expect(PairingStore.macViewer.keychainService == "com.ardasenturk.RemoteDisplay.viewer")
        #expect(PairingStore.macViewer.defaultsKey == "remoteDisplay.viewer.macs")
    }
}
