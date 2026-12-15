import Foundation

/// Body joints tracked by the app. Mirrors the 19 joints of Vision's 2D body pose,
/// but FormEngine never imports Vision, so it stays testable on any platform.
public enum Joint: String, CaseIterable, Sendable, Codable {
    case nose, leftEye, rightEye, leftEar, rightEar
    case neck
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case root
    case leftHip, rightHip
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle
}

/// A 2D point in normalized image coordinates: origin at top-left, x and y in 0...1.
public struct Point2D: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// One detected joint with the detector's confidence in 0...1.
public struct JointPoint: Equatable, Sendable, Codable {
    public var location: Point2D
    public var confidence: Double

    public init(location: Point2D, confidence: Double) {
        self.location = location
        self.confidence = confidence
    }
}

/// All joints detected in a single camera frame.
public struct PoseFrame: Equatable, Sendable, Codable {
    /// Seconds since the start of the session (monotonic).
    public var timestamp: TimeInterval
    public var joints: [Joint: JointPoint]

    public init(timestamp: TimeInterval, joints: [Joint: JointPoint]) {
        self.timestamp = timestamp
        self.joints = joints
    }

    /// The joint's location if it was detected with at least `minConfidence`.
    public func point(_ joint: Joint, minConfidence: Double = 0.3) -> Point2D? {
        guard let p = joints[joint], p.confidence >= minConfidence else { return nil }
        return p.location
    }
}
