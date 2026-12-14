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
}
