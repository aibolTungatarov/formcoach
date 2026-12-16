import Foundation

/// Decides when a set begins: waits until the whole athlete is in the picture and in the start
/// pose of the exercise, then counts down.
///
/// Time comes only from frame timestamps, so the behavior is fully reproducible in tests.
public struct SetStarter: Sendable {
    public enum State: Equatable, Sendable {
        /// Some joints that matter for the exercise are missing or at the edge of the picture.
        case notInFrame(visibleJoints: Int, requiredJoints: Int)
        /// The whole body is visible, but not in the start pose.
        case notInStartPose
        /// The start pose is held; the set begins in this many seconds.
        case countdown(Int)
        case started
    }

    /// Something to tell the athlete, who may be too far away to read the screen.
    public enum Event: Equatable, Sendable {
        case askToStepIntoFrame
        case askForStartPose
        case countdown(Int)
        case started
    }

    public struct Configuration: Sendable {
        /// The countdown begins after the pose has been held this long.
        public var holdTime: TimeInterval = 0.5
        public var countdownSeconds = 3
        /// A shorter loss of the pose, such as a detector glitch, doesn't cancel the countdown.
        public var lossTolerance: TimeInterval = 0.5
        /// How long a problem lasts before the athlete is told about it.
        public var guidanceDelay: TimeInterval = 3
        public var guidanceInterval: TimeInterval = 10
        /// Joints closer than this to the edge of the picture count as cut off.
        public var edgeMargin = 0.01

        public init() {}
    }

    public let exercise: Exercise
    public let configuration: Configuration
    public let thresholds: Thresholds
    public private(set) var state: State

    private var poseHeldSince: TimeInterval?
    private var poseLostAt: TimeInterval?
    private var problem: Event?
    private var nextGuidanceAt: TimeInterval = 0

    public init(exercise: Exercise, configuration: Configuration = .init(), thresholds: Thresholds = .default) {
        self.exercise = exercise
        self.configuration = configuration
        self.thresholds = thresholds
        state = Self.initialState(for: exercise)
    }

    /// Starts over, for example after the camera was switched.
    public mutating func reset() {
        state = Self.initialState(for: exercise)
        poseHeldSince = nil
        poseLostAt = nil
        problem = nil
    }

    public mutating func process(_ frame: PoseFrame, aspectRatio: Double) -> [Event] {
        guard state != .started else { return [] }
        let time = frame.timestamp

        if let obstacle = assess(frame, aspectRatio: aspectRatio) {
            if poseHeldSince != nil {
                let lostAt = poseLostAt ?? time
                poseLostAt = lostAt
                if time - lostAt < configuration.lossTolerance { return [] }
            }
            poseHeldSince = nil
            poseLostAt = nil
            state = obstacle
            return guidance(at: time)
        }

        poseLostAt = nil
        let heldSince = poseHeldSince ?? time
        poseHeldSince = heldSince
        let countdownTime = time - heldSince - configuration.holdTime
        // The tolerance absorbs the rounding of frame timestamps.
        guard countdownTime >= -1e-6 else { return [] }
        problem = nil
        let remaining = configuration.countdownSeconds - Int(countdownTime + 1e-6)
        let next = remaining > 0 ? State.countdown(remaining) : .started
        guard next != state else { return [] }
        state = next
        return [remaining > 0 ? .countdown(remaining) : .started]
    }

    // MARK: - Pose

    /// What prevents the start, or `nil` if the athlete is ready.
    private func assess(_ frame: PoseFrame, aspectRatio: Double) -> State? {
        let sides = BodySide.allCases.map { side in (side, visibleCount(requiredJoints(side), in: frame)) }
        let total = Self.requiredJointCount(for: exercise)
        let best = sides.max { $0.1 < $1.1 }!
        guard best.1 == total else { return .notInFrame(visibleJoints: best.1, requiredJoints: total) }
        let isReady = sides.contains { $0.1 == total && isInStartPose($0.0, frame, aspectRatio) }
        return isReady ? nil : .notInStartPose
    }

    private func requiredJoints(_ side: BodySide) -> [Joint] {
        switch exercise {
        case .squat, .lunge: [side.shoulder, side.hip, side.knee, side.ankle]
        case .pushUp: [side.shoulder, side.elbow, side.wrist, side.hip, side.ankle]
        }
    }

    private static func requiredJointCount(for exercise: Exercise) -> Int {
        exercise == .pushUp ? 5 : 4
    }

    private static func initialState(for exercise: Exercise) -> State {
        .notInFrame(visibleJoints: 0, requiredJoints: requiredJointCount(for: exercise))
    }

    private func visibleCount(_ joints: [Joint], in frame: PoseFrame) -> Int {
        let picture = configuration.edgeMargin...(1 - configuration.edgeMargin)
        return joints.count { joint in
            guard let point = frame.point(joint, minConfidence: thresholds.minJointConfidence) else { return false }
            return picture.contains(point.x) && picture.contains(point.y)
        }
    }

    /// All required joints of `side` are known to be visible.
    private func isInStartPose(_ side: BodySide, _ frame: PoseFrame, _ aspectRatio: Double) -> Bool {
        func point(_ joint: Joint) -> Point2D? { frame.point(joint, minConfidence: thresholds.minJointConfidence) }
        func lean(from lower: Joint, to upper: Joint) -> Double? {
            guard let lower = point(lower), let upper = point(upper) else { return nil }
            return Geometry.angleFromVertical(from: lower, to: upper, aspectRatio: aspectRatio)
        }
        func angle(_ a: Joint, _ vertex: Joint, _ b: Joint) -> Double? {
            guard let a = point(a), let vertex = point(vertex), let b = point(b) else { return nil }
            return Geometry.angle(a, vertex: vertex, b, aspectRatio: aspectRatio)
        }

        switch exercise {
        case .squat, .lunge:
            let straightKnee = exercise == .squat ? thresholds.squatTopKneeAngle : thresholds.lungeTopKneeAngle
            guard let torso = lean(from: side.hip, to: side.shoulder),
                  let legs = lean(from: side.ankle, to: side.hip),
                  let knee = angle(side.hip, side.knee, side.ankle)
            else { return false }
            return torso < 45 && legs < 45 && knee >= straightKnee
        case .pushUp:
            // Standing with straight arms must not count, so the body has to be close to horizontal.
            guard let body = lean(from: side.ankle, to: side.shoulder),
                  let elbow = angle(side.shoulder, side.elbow, side.wrist)
            else { return false }
            return body > 45 && elbow >= thresholds.pushUpTopElbowAngle
        }
    }

    // MARK: - Guidance

    private mutating func guidance(at time: TimeInterval) -> [Event] {
        let current: Event = if case .notInStartPose = state { .askForStartPose } else { .askToStepIntoFrame }
        if current != problem {
            problem = current
            nextGuidanceAt = time + configuration.guidanceDelay
        }
        guard time >= nextGuidanceAt else { return [] }
        nextGuidanceAt = time + configuration.guidanceInterval
        return [current]
    }
}
