import CoreGraphics
import Testing
import RemoteDisplayKit
@testable import RemoteDisplayClient

@MainActor @Suite(.serialized) struct StreamControllerTests {
    let size = CGSize(width: 800, height: 500)

    /// Reconnect opens the stream once: the layout that follows must not open a second one.
    @Test func reopeningAfterALostConnectionOpensOneStream() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        let controller = StreamController(target: .window(7), model: model)
        controller.viewSizeChanged(size, scale: 2)
        await settle()
        controller.connectionLost()
        await controller.open()
        controller.viewSizeChanged(size, scale: 2)
        await settle()
        #expect(fake.openedStreams == 2)
    }

    /// A window moved to a screen with another scale needs a stream of another size.
    @Test func aNewScaleUpdatesTheStream() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        let controller = StreamController(target: .window(7), model: model)
        controller.viewSizeChanged(size, scale: 2)
        await settle()
        controller.viewSizeChanged(size, scale: 1)
        await settle(400)
        let updates = fake.messages.compactMap { if case .updateStream(let update) = $0 { update } else { nil } }
        #expect(updates.last?.scale == 1)
    }

    /// When the connection drops, open streams say so instead of freezing on the last picture.
    @Test func aDroppedConnectionEndsTheStreams() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        let controller = StreamController(target: .window(7), model: model)
        controller.viewSizeChanged(size, scale: 2)
        await settle()
        #expect(controller.state == .live)
        fake.drop()
        await settle()
        #expect(controller.state != .live)
        #expect(controller.acceptsInput == false)
    }

    /// The remote window comes to the front when its stream window does, so typing reaches it.
    @Test func focusingAStreamRaisesItsRemoteWindow() async {
        let fake = FakeConnection()
        let model = await connectedModel(fake)
        let controller = StreamController(target: .window(7), model: model)
        controller.viewSizeChanged(size, scale: 2)
        await settle()
        #expect(controller.acceptsInput)
        controller.focusRemote()
        #expect(fake.messages.contains(.focus(windowId: 7)))
    }
}

@MainActor @Suite(.serialized) struct StreamClosingTests {
    /// A window closed while its stream is still opening must not leave the stream running on the other Mac.
    @Test func closingWhileOpeningClosesTheStream() async {
        let fake = FakeConnection(openDelay: .milliseconds(100))
        let model = await connectedModel(fake)
        let controller = StreamController(target: .window(7), model: model)
        let opening = Task { await controller.open() }
        await settle(20)
        controller.close()
        await opening.value
        #expect(fake.messages.contains { if case .closeStream = $0 { true } else { false } })
        #expect(controller.streamId == nil)
    }
}
