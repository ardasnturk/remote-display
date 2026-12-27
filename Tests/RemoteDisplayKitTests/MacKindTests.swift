import Foundation
import Testing
@testable import RemoteDisplayKit

struct MacKindTests {
    @Test(arguments: [
        ("MacBook Pro (14-inch, Nov 2024)", MacKind.laptop), ("MacBookAir10,1", .laptop),
        ("Mac mini (2024)", .mini), ("Macmini9,1", .mini), ("Arda's Mac mini", .mini), ("ardas-mac-mini", .mini),
        ("Mac Studio (2025)", .studio), ("iMac (24-inch, 2024)", .iMac),
        ("Mac Pro (2023)", .other), ("Mac16,8", .other), ("Office", .other), ("", .other),
    ])
    func kind(model: String, expected: MacKind) {
        #expect(MacKind(model: model) == expected)
    }

    /// Macs saved before models and routes existed still load, and are drawn by their name.
    @Test func anOldSavedMacStillLoads() throws {
        var mac = PairedMac(id: "a", name: "Arda's MacBook Pro", publicKey: Data(count: 32), addresses: [], port: 47900)
        let old = try DisplayJSON.encode(mac)
        #expect(!String(decoding: old, as: UTF8.self).contains("route"))
        mac = try DisplayJSON.decode(PairedMac.self, from: old)
        #expect(mac.route == nil)
        #expect(mac.kind == .laptop)
        mac.model = "Mac mini (2024)"
        #expect(mac.kind == .mini)
    }

    @Test func aStatusWithoutAModelStillDecodes() throws {
        let json = Data(#"{"macName":"Mac","version":"0.1.7","screenRecording":true,"accessibility":true}"#.utf8)
        #expect(try JSONDecoder().decode(HostStatus.self, from: json).model == nil)
    }
}
