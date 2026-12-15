import Foundation

/// 2D geometry helpers for normalized image coordinates.
///
/// Vision returns coordinates normalized independently on each axis, so a unit step in `x`
/// is not the same physical length as a unit step in `y` unless the image is square.
/// Every function that measures lengths or angles therefore accepts `aspectRatio`
/// (image width / height); `x` deltas are multiplied by it before measuring.
public enum Geometry {
    /// Interior angle at `vertex` formed by the rays to `a` and `c`, in degrees (0...180).
    ///
    /// Returns `nil` when either ray has (near) zero length.
    public static func angle(
        _ a: Point2D,
        vertex: Point2D,
        _ c: Point2D,
        aspectRatio: Double = 1
    ) -> Double? {
        let v1x = (a.x - vertex.x) * aspectRatio
        let v1y = a.y - vertex.y
        let v2x = (c.x - vertex.x) * aspectRatio
        let v2y = c.y - vertex.y
        let len1 = (v1x * v1x + v1y * v1y).squareRoot()
        let len2 = (v2x * v2x + v2y * v2y).squareRoot()
        guard len1 > epsilon, len2 > epsilon else { return nil }
        // atan2 stays accurate near 0 and 180 degrees, where acos loses about half its precision.
        let dot = v1x * v2x + v1y * v2y
        let cross = v1x * v2y - v1y * v2x
        return degrees(atan2(abs(cross), dot))
    }

    /// Euclidean distance between two points, with `x` scaled by `aspectRatio`.
    public static func distance(_ a: Point2D, _ b: Point2D, aspectRatio: Double = 1) -> Double {
        let dx = (b.x - a.x) * aspectRatio
        let dy = b.y - a.y
        return (dx * dx + dy * dy).squareRoot()
    }

    /// The point halfway between `a` and `b`.
    public static func midpoint(_ a: Point2D, _ b: Point2D) -> Point2D {
        Point2D(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    /// Unsigned angle between the segment `from -> to` and the vertical image axis,
    /// in degrees (0 = perfectly vertical, 90 = horizontal). Used for torso lean.
    ///
    /// Returns `nil` when the segment has (near) zero length.
    public static func angleFromVertical(
        from a: Point2D,
        to b: Point2D,
        aspectRatio: Double = 1
    ) -> Double? {
        let dx = abs((b.x - a.x) * aspectRatio)
        let dy = abs(b.y - a.y)
        guard dx > epsilon || dy > epsilon else { return nil }
        return degrees(atan2(dx, dy))
    }

    /// Converts radians to degrees.
    public static func degrees(_ radians: Double) -> Double {
        radians * 180 / Double.pi
    }

    /// Converts degrees to radians.
    public static func radians(_ degrees: Double) -> Double {
        degrees * Double.pi / 180
    }

    static let epsilon = 1e-9
}
