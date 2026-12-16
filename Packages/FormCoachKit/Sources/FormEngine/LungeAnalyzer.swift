import Foundation

/// Lunge analyzer, designed for a side view.
///
/// - Reps: the front (more bent) knee angle among the visible legs.
/// - Depth: deepest front knee angle above `lungeDepthKneeAngle` gives `insufficientDepth`.
/// - Torso: shoulder-hip lean above `lungeMaxTorsoLean` during a rep.
public struct LungeAnalyzer: ExerciseAnalyzer {
    public let thresholds: Thresholds
    public var aspectRatio: Double
    public private(set) var currentMetric: Double?
    private var core: AnalyzerCore

    public init(thresholds: Thresholds = .default, aspectRatio: Double = 1) {
        self.thresholds = thresholds
        self.aspectRatio = aspectRatio
        self.core = AnalyzerCore(
            configuration: thresholds.lungeRepConfiguration,
            notVisibleDelay: thresholds.bodyNotVisibleDelay
        )
    }

    public var exercise: Exercise { .lunge }
    public var repCount: Int { core.counter.repCount }
    public var phase: RepPhase { core.counter.phase }

    public mutating func process(_ frame: PoseFrame) -> [FormEvent] {
        let t = frame.timestamp
        let minC = thresholds.minJointConfidence

        var frontKnee: (side: BodySide, angle: Double)?
        for side in BodySide.allCases {
            guard
                let hip = frame.point(side.hip, minConfidence: minC),
                let knee = frame.point(side.knee, minConfidence: minC),
                let ankle = frame.point(side.ankle, minConfidence: minC),
                let angle = Geometry.angle(hip, vertex: knee, ankle, aspectRatio: aspectRatio)
            else { continue }
            if angle < (frontKnee?.angle ?? Double.infinity) {
                frontKnee = (side, angle)
            }
        }
        guard let front = frontKnee else {
            currentMetric = nil
            return core.bodyMissing(at: t)
        }
        core.bodyVisible()
        currentMetric = front.angle

        var events: [FormEvent] = []
        if core.counter.isInRep,
           let torsoSide = BodySide.mostVisible(in: frame, minConfidence: minC, chain: { [$0.shoulder, $0.hip] }),
           let shoulder = frame.point(torsoSide.shoulder, minConfidence: minC),
           let hip = frame.point(torsoSide.hip, minConfidence: minC),
           let lean = Geometry.angleFromVertical(from: hip, to: shoulder, aspectRatio: aspectRatio),
           lean > thresholds.lungeMaxTorsoLean {
            events += core.flag(.torsoTooFarForward)
        }
        events += core.advance(metric: front.angle, at: t, maxBottomMetric: thresholds.lungeDepthKneeAngle)
        return events
    }

    public mutating func reset() {
        core.reset()
        currentMetric = nil
    }
}
