// swift-tools-version: 6.0
//
// Remote Display — the Mac's windows on the iPhone and iPad.
//
// * `RemoteDisplayKit`    — both platforms: secure channel, pairing, messages, video packets.
// * `RemoteDisplayHost`   — macOS: capture, encoder, input and the stream server.
// * `RemoteDisplayClient` — the viewer: model and video for both platforms, touch screens on iOS.
//   Remote Code embeds it as its Display tab; the Mac app builds its own screens on it.
import PackageDescription

let package = Package(
    name: "RemoteDisplay",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "RemoteDisplayKit", targets: ["RemoteDisplayKit"]),
        .library(name: "RemoteDisplayHost", targets: ["RemoteDisplayHost"]),
        .library(name: "RemoteDisplayClient", targets: ["RemoteDisplayClient"]),
    ],
    targets: [
        .target(name: "RemoteDisplayKit"),
        .target(name: "RemoteDisplayHost", dependencies: ["RemoteDisplayKit"]),
        .target(name: "RemoteDisplayClient", dependencies: ["RemoteDisplayKit"], resources: [.process("Resources")]),
        .testTarget(name: "RemoteDisplayKitTests", dependencies: ["RemoteDisplayKit"], resources: [.copy("Fixtures")]),
        .testTarget(name: "RemoteDisplayHostTests", dependencies: ["RemoteDisplayHost", "RemoteDisplayKit"]),
        .testTarget(name: "RemoteDisplayClientTests", dependencies: ["RemoteDisplayClient", "RemoteDisplayKit"]),
    ],
    swiftLanguageModes: [.v6]
)
