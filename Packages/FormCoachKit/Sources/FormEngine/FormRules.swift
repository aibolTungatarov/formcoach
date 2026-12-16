import Foundation

/// How serious a form issue is.
public enum FormSeverity: Int, Sendable, Codable, CaseIterable, Comparable {
    /// Setup or informational hint (e.g. step into the frame).
    case info = 0
    /// Technique could be better.
    case warning = 1
    /// Risk of injury; should be corrected immediately.
    case critical = 2

    public static func < (lhs: FormSeverity, rhs: FormSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// A technique problem detected by an analyzer.
public enum FormIssue: String, Sendable, Codable, CaseIterable, Hashable {
    case insufficientDepth
    case kneesCaveIn
    case torsoTooFarForward
    case hipsSagging
    case hipsTooHigh
    case bodyNotVisible

    /// Short voice and on-screen cue.
    public var cue: String {
        switch self {
        case .insufficientDepth: localized(ru: "Глубже", en: "Go deeper")
        case .kneesCaveIn: localized(ru: "Колени наружу", en: "Knees out")
        case .torsoTooFarForward: localized(ru: "Грудь выше", en: "Chest up")
        case .hipsSagging: localized(ru: "Не прогибай поясницу", en: "Don't let your hips sag")
        case .hipsTooHigh: localized(ru: "Опусти таз", en: "Lower your hips")
        case .bodyNotVisible: localized(ru: "Встань в кадр целиком", en: "Step fully into the frame")
        }
    }

    public var severity: FormSeverity {
        switch self {
        case .kneesCaveIn, .hipsSagging: .critical
        case .insufficientDepth, .torsoTooFarForward, .hipsTooHigh: .warning
        case .bodyNotVisible: .info
        }
    }
}

/// A completed rep together with the issues observed during it.
public struct RepResult: Equatable, Sendable, Codable {
    public var summary: RepSummary
    /// Issues seen during the rep, in `FormIssue.allCases` order, without duplicates.
    public var issues: [FormIssue]

    public init(summary: RepSummary, issues: [FormIssue]) {
        self.summary = summary
        self.issues = issues
    }

    /// `true` when no issue was detected.
    public var isClean: Bool { issues.isEmpty }
}

/// Output of `ExerciseAnalyzer.process(_:)`.
public enum FormEvent: Equatable, Sendable {
    case repStarted(index: Int)
    /// The rep reached the counting bottom; `metric` is the driving angle in degrees.
    case reachedBottom(metric: Double)
    case repCompleted(RepResult)
    /// A live issue. Each issue is emitted at most once per rep
    /// (`bodyNotVisible` once per period of invisibility).
    case issue(FormIssue)
}

/// Analyzes a stream of (preferably smoothed, see `PoseSmoother`) pose frames for one exercise.
public protocol ExerciseAnalyzer: Sendable {
    var exercise: Exercise { get }
    var thresholds: Thresholds { get }
    /// Image width / height of the frames' coordinate space.
    var aspectRatio: Double { get set }
    /// Completed reps so far.
    var repCount: Int { get }
    var phase: RepPhase { get }
    /// Value of the rep-driving metric (degrees) in the last frame, if measurable.
    var currentMetric: Double? { get }

    /// Consumes one frame and returns the resulting events.
    mutating func process(_ frame: PoseFrame) -> [FormEvent]
    /// Starts a new set.
    mutating func reset()
}

extension Exercise {
    /// Creates the analyzer for this exercise.
    public func makeAnalyzer(thresholds: Thresholds = .default, aspectRatio: Double = 1) -> any ExerciseAnalyzer {
        switch self {
        case .squat:
            return SquatAnalyzer(thresholds: thresholds, aspectRatio: aspectRatio)
        case .pushUp:
            return PushUpAnalyzer(thresholds: thresholds, aspectRatio: aspectRatio)
        case .lunge:
            return LungeAnalyzer(thresholds: thresholds, aspectRatio: aspectRatio)
        }
    }
}

// MARK: - Shared internals

/// Left/right joint lookup.
enum BodySide: Sendable, CaseIterable {
    case left, right

    var shoulder: Joint { self == .left ? .leftShoulder : .rightShoulder }
    var elbow: Joint { self == .left ? .leftElbow : .rightElbow }
    var wrist: Joint { self == .left ? .leftWrist : .rightWrist }
    var hip: Joint { self == .left ? .leftHip : .rightHip }
    var knee: Joint { self == .left ? .leftKnee : .rightKnee }
    var ankle: Joint { self == .left ? .leftAnkle : .rightAnkle }

    /// The side whose joints in `chain` are all detected with the highest total confidence.
    static func mostVisible(
        in frame: PoseFrame,
        minConfidence: Double,
        chain: (BodySide) -> [Joint]
    ) -> BodySide? {
        var best: (side: BodySide, score: Double)?
        for side in BodySide.allCases {
            var score = 0.0
            var complete = true
            for joint in chain(side) {
                guard let p = frame.joints[joint], p.confidence >= minConfidence else {
                    complete = false
                    break
                }
                score += p.confidence
            }
            if complete, score > (best?.score ?? -1) {
                best = (side, score)
            }
        }
        return best?.side
    }
}

/// Rep counting, per-rep issue de-duplication and visibility tracking shared by analyzers.
struct AnalyzerCore: Sendable {
    var counter: RepCounter
    var notVisibleDelay: TimeInterval
    private(set) var repIssues: Set<FormIssue> = []
    private var invisibleSince: TimeInterval?
    private var reportedNotVisible = false

    init(configuration: RepCounter.Configuration, notVisibleDelay: TimeInterval) {
        self.counter = RepCounter(configuration: configuration)
        self.notVisibleDelay = notVisibleDelay
    }

    mutating func bodyMissing(at t: TimeInterval) -> [FormEvent] {
        let since = invisibleSince ?? t
        invisibleSince = since
        if !reportedNotVisible, t - since >= notVisibleDelay {
            reportedNotVisible = true
            return [.issue(.bodyNotVisible)]
        }
        return []
    }

    mutating func bodyVisible() {
        invisibleSince = nil
        reportedNotVisible = false
    }

    /// Records `issue` for the current rep; returns an `.issue` event the first time.
    mutating func flag(_ issue: FormIssue) -> [FormEvent] {
        repIssues.insert(issue).inserted ? [.issue(issue)] : []
    }

    /// Advances the rep counter. A completed rep whose minimum metric is above
    /// `maxBottomMetric` gets `insufficientDepth`.
    mutating func advance(metric: Double, at t: TimeInterval, maxBottomMetric: Double) -> [FormEvent] {
        var out: [FormEvent] = []
        for event in counter.update(metric: metric, timestamp: t) {
            switch event {
            case .repStarted(let index):
                out.append(.repStarted(index: index))
            case .reachedBottom(let value):
                out.append(.reachedBottom(metric: value))
            case .repDiscarded:
                repIssues.removeAll()
            case .repCompleted(let summary):
                if summary.minMetric > maxBottomMetric {
                    out += flag(.insufficientDepth)
                }
                let issues = FormIssue.allCases.filter { repIssues.contains($0) }
                out.append(.repCompleted(RepResult(summary: summary, issues: issues)))
                repIssues.removeAll()
            }
        }
        return out
    }

    mutating func reset() {
        counter.reset()
        repIssues.removeAll()
        invisibleSince = nil
        reportedNotVisible = false
    }
}
