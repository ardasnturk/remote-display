import Testing
@testable import RemoteDisplayKit

struct ConnectOrderTests {
    @Test func localAddressesGoBeforeTailscale() {
        let addresses = [
            HostAddress(host: "100.101.102.103", kind: .tailscale),
            HostAddress(host: "192.168.1.34", kind: .local),
            HostAddress(host: "mac.tailnet.ts.net", kind: .magicDNS),
            HostAddress(host: "10.0.0.5", kind: .hint),
            HostAddress(host: "192.168.1.34", kind: .local),
        ]
        let schedule = DisplayClient.schedule(addresses)
        #expect(schedule.map(\.host) == ["192.168.1.34", "10.0.0.5", "100.101.102.103", "mac.tailnet.ts.net"])
        #expect(schedule[0].delay == .zero)
        #expect(schedule[1].delay < .seconds(1))
        #expect(schedule[2].delay >= DisplayClient.tailscaleDelay)
        #expect(schedule[3].delay > schedule[2].delay)
    }

    @Test func aChosenRouteLeavesTheOtherOut() {
        let addresses = [
            HostAddress(host: "100.101.102.103", kind: .tailscale),
            HostAddress(host: "192.168.1.34", kind: .local),
        ]
        #expect(DisplayClient.schedule(addresses, route: .local).map(\.host) == ["192.168.1.34"])
        let tailscale = DisplayClient.schedule(addresses, route: .tailscale)
        #expect(tailscale.map(\.host) == ["100.101.102.103"])
        #expect(tailscale[0].delay == .zero)
    }
}

extension ConnectOrderTests {
    @Test func tailscaleHintsNeverWinALocalOnlyRace() {
        let hints = ["100.100.10.7", "mac.example.ts.net", "fd7a:115c:a1e0::123", "192.168.1.30"]
            .map { HostAddress(host: $0, kind: .hint) }
        #expect(DisplayClient.schedule(hints, route: .local).map(\.host) == ["192.168.1.30"])
        #expect(DisplayClient.schedule(hints, route: .tailscale).count == 3)
    }
}
