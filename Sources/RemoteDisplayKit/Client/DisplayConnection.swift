import Foundation

/// What the screens need from a Mac: requests with answers, pushes, input and video per stream.
/// `DisplayClient` is a real Mac over the network; the demo answers inside the app.
public protocol DisplayConnection: AnyObject, Sendable {
    var mac: PairedMac { get }
    /// Messages the Mac sends on its own (`windowsChanged`, `clipboard`, `streamEnded`, `status`…).
    var events: AsyncStream<HostMessage> { get }
    var isClosed: Bool { get }
    /// The way the connection goes; nil when there is no network in between.
    var path: ConnectionPath? { get }
    /// Sends without waiting for an answer (input, clipboard).
    func send(_ message: ClientMessage)
    /// Sends and waits for the answer. An `error` answer throws `DisplayError`.
    func request(_ message: ClientMessage, timeout: Double) async throws -> HostMessage
    /// Video for `streamId` goes to `handler`.
    func onVideo(_ streamId: UInt32, _ handler: (@Sendable (VideoPacket) -> Void)?)
    func close()
}

extension DisplayConnection {
    public var path: ConnectionPath? { nil }

    public func request(_ message: ClientMessage) async throws -> HostMessage {
        try await request(message, timeout: 15)
    }
}

extension DisplayClient: DisplayConnection {}
