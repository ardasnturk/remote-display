import Foundation

/// What a Mac looks like, for its picture on the device.
public enum MacKind: String, Sendable, Hashable, CaseIterable {
    case laptop, mini, studio, iMac, other

    /// Reads a product name ("MacBook Pro (14-inch, Nov 2024)"), a model identifier ("Macmini9,1")
    /// or the name someone gave the Mac ("Arda's Mac mini").
    public init(model: String) {
        let text = model.lowercased().filter { !$0.isWhitespace && $0 != "-" }
        self = if text.contains("macbook") {
            .laptop
        } else if text.contains("macmini") {
            .mini
        } else if text.contains("macstudio") {
            .studio
        } else if text.contains("imac") {
            .iMac
        } else {
            .other
        }
    }
}

/// Which way to a paired Mac.
public enum ConnectionRoute: String, Sendable, Hashable, Codable, CaseIterable {
    /// The local network first, then Tailscale.
    case automatic
    case local
    case tailscale
}
