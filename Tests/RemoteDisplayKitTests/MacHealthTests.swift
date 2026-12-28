import Foundation
import Testing
@testable import RemoteDisplayKit

struct MacHealthTests {
    @Test func statusCarriesHealthAndActions() throws {
        let status = HostStatus(macName: "Mac", version: "1", screenRecording: true, accessibility: true,
                                health: MacHealth(battery: 82, onPower: true, freeDisk: 362_000_000_000), actions: ["lock", "sleep", "dance"])
        let envelope = ControlEnvelope<HostMessage>(.status(status))
        #expect(try ControlEnvelope<HostMessage>.decode(envelope.encoded()) == envelope)
    }

    @Test func unlockingRoundTripsAndOldMacsSayNothingAboutTheLock() throws {
        let envelope = ControlEnvelope<ClientMessage>(.unlock(password: "p ä\"1"), id: 4)
        #expect(try ControlEnvelope<ClientMessage>.decode(envelope.encoded()) == envelope)
        let old = Data(#"{"type":"status","payload":{"macName":"Mac","version":"0.2.0","screenRecording":true,"accessibility":true}}"#.utf8)
        guard case .status(let status) = try ControlEnvelope<HostMessage>.decode(old).message else { Issue.record("not a status"); return }
        #expect(status.locked == nil)
    }

    @Test func theLoadRoundTripsAndOldMacsDoNotReportIt() throws {
        let question = ControlEnvelope<ClientMessage>(.load, id: 5)
        #expect(try ControlEnvelope<ClientMessage>.decode(question.encoded()) == question)
        let answer = ControlEnvelope<HostMessage>(.load(MacLoad(cpu: 0.29, memory: 0.57, received: 4_970_000, sent: 12)), re: 5)
        #expect(try ControlEnvelope<HostMessage>.decode(answer.encoded()) == answer)
        let old = Data(#"{"type":"status","payload":{"macName":"Mac","version":"0.3.0","screenRecording":true,"accessibility":true,"locked":false}}"#.utf8)
        guard case .status(let status) = try ControlEnvelope<HostMessage>.decode(old).message else { Issue.record("not a status"); return }
        #expect(status.reportsLoad == nil)
    }

    @Test(arguments: SystemAction.allCases) func actionsRoundTrip(action: SystemAction) throws {
        let envelope = ControlEnvelope<ClientMessage>(.system(action), id: 3)
        #expect(try ControlEnvelope<ClientMessage>.decode(envelope.encoded()) == envelope)
    }

    @Test(arguments: [("MacBook Pro (14-inch, Nov 2024)", "14-inch, Nov 2024"), ("Mac mini (2024)", "2024"), ("MacBookPro16,1", nil), (")(", nil)] as [(String, String?)])
    func modelDetail(model: String, expected: String?) {
        var mac = PairedMac(id: "a", name: "a", publicKey: Data(), addresses: [], port: 1)
        mac.model = model
        #expect(mac.modelDetail == expected)
    }

    @Test func thePathFollowsTheAddressThatAnswered() {
        let mac = PairedMac(id: "a", name: "a", publicKey: Data(), addresses: [
            HostAddress(host: "192.168.1.2", kind: .local), HostAddress(host: "100.64.0.1", kind: .tailscale), HostAddress(host: "m.ts.net", kind: .magicDNS),
        ], port: 1)
        #expect(DisplayClient.path(to: "192.168.1.2", of: mac) == .local)
        #expect(DisplayClient.path(to: "Bonjour", of: mac) == .local)
        #expect(DisplayClient.path(to: "100.64.0.1", of: mac) == .tailscale)
        #expect(DisplayClient.path(to: "m.ts.net", of: mac) == .tailscale)
    }

    /// A probe that finds an answer doesn't wait for the address that never does.
    @Test(.timeLimit(.minutes(1))) func aProbeDoesNotWaitForDeadAddresses() async throws {
        let listener = try LocalListener()
        defer { listener.close() }
        let port = try await listener.port()
        // 192.0.2.0/24 is reserved for documentation: nothing answers there.
        let mac = PairedMac(id: "none", name: "a", publicKey: Data(), addresses: [
            HostAddress(host: "192.0.2.1", kind: .local), HostAddress(host: "127.0.0.1", kind: .local),
        ], port: Int(port))
        let start = ContinuousClock.now
        let reach = await DisplayClient.probe(mac)
        #expect(reach?.path == .local)
        #expect(ContinuousClock.now - start < .seconds(2.5))
    }

    @Test func aMacThatIsGoneIsNotReached() async {
        var mac = PairedMac(id: "none", name: "a", publicKey: Data(), addresses: [HostAddress(host: "127.0.0.1", kind: .tailscale)], port: 1)
        mac.route = .tailscale
        #expect(await DisplayClient.probe(mac) == nil)
    }
}
