import Foundation

/// Push-up analyzer, designed for a side view.
///
/// - Reps: elbow angle (shoulder-elbow-wrist) on the more visible side.
/// - Depth: deepest elbow angle above `pushUpDepthElbowAngle` gives `insufficientDepth`.
/// - Body line: shoulder-hip-ankle angle below `pushUpMinBodyLineAngle` gives `hipsSagging`
///   when the hip is below the shoulder-ankle line, `hipsTooHigh` when above. Checked
///   whenever the athlete is in position (any phase but `idle`).
public struct PushUpAnalyzer: ExerciseAnalyzer {
    public let thresholds: Thresholds
    public var aspectRatio: Double
    public private(set) var currentMetric: Double?
    private var core: AnalyzerCore

    public init(thresholds: Thresholds = .default, aspectRatio: Double = 1) {
        self.thresholds = thresholds
        self.aspectRatio = aspectRatio
        self.core = AnalyzerCore(
            configuration: thresholds.pushUpRepConfiguration,
            notVisibleDelay: thresholds.bodyNotVisibleDelay
        )
    }

    public var exercise: Exercise { .pushUp }
    public var repCount: Int { core.counter.repCount }
    public var phase: RepPhase { core.counter.phase }

    public mutating func process(_ frame: PoseFrame) -> [FormEvent] {
        let t = frame.timestamp
        let minC = thresholds.minJointConfidence
        guard
            let side = BodySide.mostVisible(in: frame, minConfidence: minC, chain: { [$0.shoulder, $0.elbow, $0.wrist] }),
            let shoulder = frame.point(side.shoulder, minConfidence: minC),
            let elbow = frame.point(side.elbow, minConfidence: minC),
            let wrist = frame.point(side.wrist, minConfidence: minC),
            let elbowAngle = Geometry.angle(shoulder, vertex: elbow, wrist, aspectRatio: aspectRatio)
        else {
            currentMetric = nil
            return core.bodyMissing(at: t)
        }
        core.bodyVisible()
        currentMetric = elbowAngle

        var events: [FormEvent] = []
        if core.counter.phase != .idle,
           let hip = frame.point(side.hip, minConfidence: minC),
           let ankle = frame.point(side.ankle, minConfidence: minC),
           let issue = bodyLineIssue(shoulder: shoulder, hip: hip, ankle: ankle) {
            events += core.flag(issue)
        }
        events += core.advance(metric: elbowAngle, at: t, maxBottomMetric: thresholds.pushUpDepthElbowAngle)
        return events
    }

    public mutating func reset() {
        core.reset()
        currentMetric = nil
    }

    func bodyLineIssue(shoulder: Point2D, hip: Point2D, ankle: Point2D) -> FormIssue? {
        guard let lineAngle = Geometry.angle(shoulder, vertex: hip, ankle, aspectRatio: aspectRatio),
              lineAngle < thresholds.pushUpMinBodyLineAngle
        else { return nil }
        let dx = ankle.x - shoulder.x
        guard abs(dx) > Geometry.epsilon else { return nil }
        let t = (hip.x - shoulder.x) / dx
        let lineY = shoulder.y + t * (ankle.y - shoulder.y)
        // Image y grows downwards: a hip below the line has a larger y.
        return hip.y > lineY ? .hipsSagging : .hipsTooHigh
    }
}
