import Foundation

/// Tunable thresholds for all analyzers. Angles are in degrees, times in seconds.
/// Angles are measured in the 2D image plane, so they assume a side view unless noted.
public struct Thresholds: Sendable, Equatable {
    // MARK: General

    /// Joints below this detector confidence are ignored. Default 0.3.
    public var minJointConfidence: Double = 0.3
    /// Required joints missing for this long emits `bodyNotVisible`. Default 0.7 s.
    public var bodyNotVisibleDelay: TimeInterval = 0.7
    /// Hysteresis band for all rep counters. Default 5°.
    public var hysteresis: Double = 5

    // MARK: Squat (knee angle hip-knee-ankle)

    /// Knee angle at or above which the athlete is standing. Default 160°.
    public var squatTopKneeAngle: Double = 160
    /// Knee angle at or below which a rep is counted. Default 130°.
    public var squatBottomKneeAngle: Double = 130
    /// A rep whose minimum knee angle stays above this is too shallow
    /// (roughly thighs parallel to the floor). Default 100°.
    public var squatDepthKneeAngle: Double = 100
    /// Maximum shoulder-hip lean from vertical during a rep. Default 50°.
    public var squatMaxTorsoLean: Double = 50
    /// Front view: knee distance / ankle distance below this means knees cave in. Default 0.8.
    public var kneeCaveInRatio: Double = 0.8
    /// Front view is assumed when hip width / thigh length is at least this. Default 0.5.
    public var frontViewMinHipWidthRatio: Double = 0.5
    /// Minimum squat rep duration. Default 0.8 s.
    public var squatMinRepDuration: TimeInterval = 0.8

    // MARK: Push-up (elbow angle shoulder-elbow-wrist)

    /// Elbow angle at or above which arms are extended. Default 150°.
    public var pushUpTopElbowAngle: Double = 150
    /// Elbow angle at or below which a rep is counted. Default 115°.
    public var pushUpBottomElbowAngle: Double = 115
    /// A rep whose minimum elbow angle stays above this is too shallow. Default 100°.
    public var pushUpDepthElbowAngle: Double = 100
    /// Shoulder-hip-ankle angle below this means the body is not straight. Default 160°.
    public var pushUpMinBodyLineAngle: Double = 160
    /// Minimum push-up rep duration. Default 0.5 s.
    public var pushUpMinRepDuration: TimeInterval = 0.5

    // MARK: Lunge (front knee angle)

    /// Knee angle at or above which the athlete is standing. Default 160°.
    public var lungeTopKneeAngle: Double = 160
    /// Front knee angle at or below which a rep is counted. Default 125°.
    public var lungeBottomKneeAngle: Double = 125
    /// A rep whose minimum front knee angle stays above this is too shallow. Default 105°.
    public var lungeDepthKneeAngle: Double = 105
    /// Maximum shoulder-hip lean from vertical during a lunge. Default 30°.
    public var lungeMaxTorsoLean: Double = 30
    /// Minimum lunge rep duration. Default 0.8 s.
    public var lungeMinRepDuration: TimeInterval = 0.8

    /// Creates thresholds with the documented defaults; adjust fields as needed.
    public init() {}

    /// The documented defaults.
    public static let `default` = Thresholds()

    /// Rep counter configuration for the squat.
    public var squatRepConfiguration: RepCounter.Configuration {
        RepCounter.Configuration(
            topThreshold: squatTopKneeAngle, bottomThreshold: squatBottomKneeAngle,
            hysteresis: hysteresis, minRepDuration: squatMinRepDuration
        )
    }

    /// Rep counter configuration for the push-up.
    public var pushUpRepConfiguration: RepCounter.Configuration {
        RepCounter.Configuration(
            topThreshold: pushUpTopElbowAngle, bottomThreshold: pushUpBottomElbowAngle,
            hysteresis: hysteresis, minRepDuration: pushUpMinRepDuration
        )
    }

    /// Rep counter configuration for the lunge.
    public var lungeRepConfiguration: RepCounter.Configuration {
        RepCounter.Configuration(
            topThreshold: lungeTopKneeAngle, bottomThreshold: lungeBottomKneeAngle,
            hysteresis: hysteresis, minRepDuration: lungeMinRepDuration
        )
    }
}
