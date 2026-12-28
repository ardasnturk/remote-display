import CoreGraphics
import Testing
@testable import RemoteDisplayClient

@Suite struct StreamGeometryTests {
    let rect = CGRect(x: 0, y: 150, width: 800, height: 500)

    @Test func fitsTheVideoInsideTheView() {
        let fitted = StreamGeometry.fittedRect(videoSize: CGSize(width: 1600, height: 1000), in: CGRect(x: 0, y: 0, width: 800, height: 800))
        #expect(fitted == CGRect(x: 0, y: 150, width: 800, height: 500))
    }

    @Test func normalizesPointsInThePicture() throws {
        let center = try #require(StreamGeometry.normalized(CGPoint(x: 400, y: 400), in: rect))
        #expect(center == (0.5, 0.5))
        let edge = try #require(StreamGeometry.normalized(CGPoint(x: -10, y: 400), in: rect))
        #expect(edge == (0.0, 0.5))
    }

    @Test func ignoresPointsInTheBars() {
        #expect(StreamGeometry.normalized(CGPoint(x: 400, y: 100), in: rect) == nil)
    }

    @Test func clampsToTheNearestPoint() throws {
        let nearest = try #require(StreamGeometry.nearest(CGPoint(x: 900, y: 50), in: rect))
        #expect(nearest == (1.0, 0.0))
    }

    @Test func convertsViewPointsToMacPoints() {
        #expect(StreamGeometry.macPointsPerViewPoint(macWidth: 1600, videoRect: rect) == 2)
        #expect(StreamGeometry.macPointsPerViewPoint(macWidth: nil, videoRect: rect) == 1)
    }

    @Test func theTrackpadIsFineWhenSlowAndFarWhenFast() {
        #expect(StreamGeometry.pointerGain(speed: 20) < 1)
        #expect(StreamGeometry.pointerGain(speed: 900) > 2)
        #expect(StreamGeometry.pointerGain(speed: 50_000) == 2.4)
    }

    @Test func thePointerMovesFromWhereItIsAndStopsAtTheEdges() {
        let slow = StreamGeometry.pointer(CGPoint(x: 0.5, y: 0.5), movedBy: CGPoint(x: 10, y: 0), in: 1, videoRect: rect)
        #expect(abs(slow.x - (0.5 + 10 * 0.6 / 800)) < 1e-9)
        #expect(slow.y == 0.5)
        let far = StreamGeometry.pointer(CGPoint(x: 0.9, y: 0.1), movedBy: CGPoint(x: 5000, y: -5000), in: 0.1, videoRect: rect)
        #expect(far == CGPoint(x: 1, y: 0))
        // Two touches with the same time don't divide by zero, and no picture means no move.
        #expect(StreamGeometry.pointer(.zero, movedBy: CGPoint(x: 1, y: 1), in: 0, videoRect: rect).x.isFinite)
        #expect(StreamGeometry.pointer(CGPoint(x: 0.3, y: 0.3), movedBy: CGPoint(x: 9, y: 9), in: 0.1, videoRect: .zero) == CGPoint(x: 0.3, y: 0.3))
    }

    @Test func zoomingInMakesThePointerFiner() {
        let start = CGPoint(x: 0.5, y: 0.5), delta = CGPoint(x: 20, y: 0)
        let whole = StreamGeometry.pointer(start, movedBy: delta, in: 0.1, videoRect: rect)
        let zoomed = StreamGeometry.pointer(start, movedBy: delta, in: 0.1, videoRect: rect.applying(CGAffineTransform(scaleX: 4, y: 4)))
        #expect(abs((whole.x - 0.5) - (zoomed.x - 0.5) * 4) < 1e-9)
    }
}
