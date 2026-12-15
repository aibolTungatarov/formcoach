import Foundation
import FormEngine

/// Pure coordinate math shared by every pose provider. It does not depend on Vision,
/// so it is unit-tested on any platform.
public enum PoseCoordinates {
    /// Converts a Vision normalized point (origin at bottom-left, y up) to the
    /// FormEngine convention (origin at top-left, y down). Both use 0...1.
    ///
    /// - Parameters:
    ///   - x: Vision normalized x.
    ///   - y: Vision normalized y (0 = bottom of the image).
    ///   - mirrored: `true` for the front camera when the preview is shown mirrored,
    ///     so the skeleton lines up with what the user sees.
    /// - Returns: The point in top-left normalized space, clamped to 0...1.
    public static func topLeftNormalized(visionX x: Double, visionY y: Double, mirrored: Bool = false) -> Point2D {
        let flippedY = 1 - y
        let outX = mirrored ? 1 - x : x
        return Point2D(x: clamp01(outX), y: clamp01(flippedY))
    }

    /// Builds a `PoseFrame` from raw Vision-space joints, dropping joints whose
    /// confidence is not above `minimumConfidence` (Vision reports 0 for invalid points).
    public static func frame(
        timestamp: TimeInterval,
        visionJoints: [Joint: (x: Double, y: Double, confidence: Double)],
        mirrored: Bool = false,
        minimumConfidence: Double = 0
    ) -> PoseFrame {
        var joints: [Joint: JointPoint] = [:]
        for (joint, raw) in visionJoints where raw.confidence > minimumConfidence {
            joints[joint] = JointPoint(
                location: topLeftNormalized(visionX: raw.x, visionY: raw.y, mirrored: mirrored),
                confidence: clamp01(raw.confidence)
            )
        }
        return PoseFrame(timestamp: timestamp, joints: joints)
    }

    static func clamp01(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}
