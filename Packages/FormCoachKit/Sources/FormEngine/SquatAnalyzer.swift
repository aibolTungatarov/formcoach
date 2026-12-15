import Foundation

/// Squat analyzer, designed for a side view.
///
/// - Reps: knee angle (hip-knee-ankle) on the more visible side drives `RepCounter`.
/// - Depth: a rep whose deepest knee angle stays above `squatDepthKneeAngle` gets `insufficientDepth`.
/// - Torso: shoulder-hip lean from vertical above `squatMaxTorsoLean` during a rep.
/// - Knees cave in: only when the athlete faces the camera (both legs visible and hips wide
///   relative to thigh length) and knee distance / ankle distance < `kneeCaveInRatio`.
public struct SquatAnalyzer: ExerciseAnalyzer {
    public let thresholds: Thresholds
    public var aspectRatio: Double
    public private(set) var currentMetric: Double?
    private var core: AnalyzerCore

    public init(thresholds: Thresholds = .default, aspectRatio: Double = 1) {
        self.thresholds = thresholds
        self.aspectRatio = aspectRatio
        self.core = AnalyzerCore(
            configuration: thresholds.squatRepConfiguration,
            notVisibleDelay: thresholds.bodyNotVisibleDelay
        )
    }

    public var exercise: Exercise { .squat }
    public var repCount: Int { core.counter.repCount }
    public var phase: RepPhase { core.counter.phase }

    public mutating func process(_ frame: PoseFrame) -> [FormEvent] {
        let t = frame.timestamp
        let minC = thresholds.minJointConfidence
        guard
            let side = BodySide.mostVisible(in: frame, minConfidence: minC, chain: { [$0.hip, $0.knee, $0.ankle] }),
            let hip = frame.point(side.hip, minConfidence: minC),
            let knee = frame.point(side.knee, minConfidence: minC),
            let ankle = frame.point(side.ankle, minConfidence: minC),
            let kneeAngle = Geometry.angle(hip, vertex: knee, ankle, aspectRatio: aspectRatio)
        else {
            currentMetric = nil
            return core.bodyMissing(at: t)
        }
        core.bodyVisible()
        currentMetric = kneeAngle

        var events: [FormEvent] = []
        if core.counter.isInRep,
           let shoulder = frame.point(side.shoulder, minConfidence: minC),
           let lean = Geometry.angleFromVertical(from: hip, to: shoulder, aspectRatio: aspectRatio),
           lean > thresholds.squatMaxTorsoLean {
            events += core.flag(.torsoTooFarForward)
        }
        if let ratio = kneeToAnkleRatio(in: frame), ratio < thresholds.kneeCaveInRatio {
            events += core.flag(.kneesCaveIn)
        }
        events += core.advance(metric: kneeAngle, at: t, maxBottomMetric: thresholds.squatDepthKneeAngle)
        return events
    }

    public mutating func reset() {
        core.reset()
        currentMetric = nil
    }

    /// Knee distance / ankle distance when the athlete faces the camera, else `nil`.
    func kneeToAnkleRatio(in frame: PoseFrame) -> Double? {
        let minC = thresholds.minJointConfidence
        guard
            let lHip = frame.point(.leftHip, minConfidence: minC),
            let rHip = frame.point(.rightHip, minConfidence: minC),
            let lKnee = frame.point(.leftKnee, minConfidence: minC),
            let rKnee = frame.point(.rightKnee, minConfidence: minC),
            let lAnkle = frame.point(.leftAnkle, minConfidence: minC),
            let rAnkle = frame.point(.rightAnkle, minConfidence: minC)
        else { return nil }

        let hipWidth = Geometry.distance(lHip, rHip, aspectRatio: aspectRatio)
        let thigh = Geometry.distance(
            Geometry.midpoint(lHip, rHip), Geometry.midpoint(lKnee, rKnee), aspectRatio: aspectRatio
        )
        let ankleDistance = Geometry.distance(lAnkle, rAnkle, aspectRatio: aspectRatio)
        guard thigh > Geometry.epsilon, ankleDistance > 0.01,
              hipWidth / thigh >= thresholds.frontViewMinHipWidthRatio
        else { return nil }
        return Geometry.distance(lKnee, rKnee, aspectRatio: aspectRatio) / ankleDistance
    }
}
