import CoreGraphics

/// Where a stream's picture sits in its view, and how view points map onto the Mac.
public enum StreamGeometry {
    /// The picture's rectangle when it fits `bounds` without cropping, centred.
    public static func fittedRect(videoSize: CGSize, in bounds: CGRect) -> CGRect {
        guard videoSize.width > 0, videoSize.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / videoSize.width, bounds.height / videoSize.height)
        let size = CGSize(width: videoSize.width * scale, height: videoSize.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// `point` in the picture, 0…1 from its top left; nil outside it, with a small margin at the edges.
    public static func normalized(_ point: CGPoint, in videoRect: CGRect) -> (Double, Double)? {
        guard videoRect.width > 0, videoRect.height > 0 else { return nil }
        let x = (point.x - videoRect.minX) / videoRect.width
        let y = (point.y - videoRect.minY) / videoRect.height
        guard (-0.02...1.02).contains(x), (-0.02...1.02).contains(y) else { return nil }
        return (Double(min(max(x, 0), 1)), Double(min(max(y, 0), 1)))
    }

    /// The point of the picture nearest to `point`, 0…1.
    public static func nearest(_ point: CGPoint, in videoRect: CGRect) -> (Double, Double)? {
        guard videoRect.width > 0, videoRect.height > 0 else { return nil }
        let x = min(max((point.x - videoRect.minX) / videoRect.width, 0), 1)
        let y = min(max((point.y - videoRect.minY) / videoRect.height, 0), 1)
        return (Double(x), Double(y))
    }

    /// Mac points per point of the view, so content moves by the distance the finger or trackpad did.
    public static func macPointsPerViewPoint(macWidth: Double?, videoRect: CGRect) -> Double {
        guard let macWidth, videoRect.width > 0 else { return 1 }
        return macWidth / Double(videoRect.width)
    }

    /// How far the pointer goes for a finger on the trackpad moving at `speed` (points a second):
    /// less than the finger when slow, to hit small buttons, and more when fast, to cross the screen.
    public static func pointerGain(speed: Double) -> Double {
        min(2.4, 0.6 + max(0, speed - 40) / 450)
    }

    /// The pointer (0…1 in the picture) after a finger moved by `delta`. It stops at the edges.
    /// Zoomed in, the picture is larger, so the same finger moves the pointer less far on the Mac.
    public static func pointer(_ pointer: CGPoint, movedBy delta: CGPoint, in seconds: Double, videoRect: CGRect) -> CGPoint {
        guard videoRect.width > 0, videoRect.height > 0 else { return pointer }
        // Two touches may carry the same time.
        let gain = pointerGain(speed: hypot(delta.x, delta.y) / max(seconds, 1.0 / 240))
        return CGPoint(x: min(1, max(0, pointer.x + delta.x * gain / videoRect.width)),
                       y: min(1, max(0, pointer.y + delta.y * gain / videoRect.height)))
    }
}
