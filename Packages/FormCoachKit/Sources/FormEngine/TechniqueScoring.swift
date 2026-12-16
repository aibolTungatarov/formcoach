import Foundation

/// Turns the issues found by the analyzers into 0...100 technique scores.
///
/// Rep: `100 - sum(penalty(issue.severity))` over the distinct issues of the rep, clamped to 0...100.
///
/// | Severity   | Penalty |
/// |------------|---------|
/// | `info`     | 0 (a setup hint such as `bodyNotVisible`, not a technique error) |
/// | `warning`  | 20      |
/// | `critical` | 35      |
///
/// Set: the mean of its rep scores, rounded half up. A set without reps scores 0; such sets
/// are never saved, so the value only matters for an empty report.
///
/// Everything is integer arithmetic on value types: the same input always gives the same score.
public enum TechniqueScoring {
    public static let maxScore = 100

    /// Points taken off a rep for one issue of the given severity.
    public static func penalty(for severity: FormSeverity) -> Int {
        switch severity {
        case .info: 0
        case .warning: 20
        case .critical: 35
        }
    }

    /// Score of a rep with these issues. Duplicates count once; order doesn't matter.
    public static func score(issues: [FormIssue]) -> Int {
        let total = Set(issues).reduce(0) { $0 + penalty(for: $1.severity) }
        return clamp(maxScore - total)
    }

    public static func score(rep: RepResult) -> Int {
        score(issues: rep.issues)
    }

    /// Score of a set from its completed reps; 0 when there are none.
    public static func score(reps: [RepResult]) -> Int {
        setScore(repScores: reps.map { score(rep: $0) })
    }

    /// Score of a set from already computed rep scores; 0 when there are none.
    public static func setScore(repScores: [Int]) -> Int {
        guard !repScores.isEmpty else { return 0 }
        let total = repScores.reduce(0) { $0 + clamp($1) }
        let count = repScores.count
        return (2 * total + count) / (2 * count)
    }

    private static func clamp(_ value: Int) -> Int {
        min(max(value, 0), maxScore)
    }
}

extension FormIssue {
    /// Description for reports and charts. `cue` is the short voice command.
    public var title: String {
        switch self {
        case .insufficientDepth: localized(ru: "Недостаточная глубина", en: "Not enough depth")
        case .kneesCaveIn: localized(ru: "Колени заваливаются внутрь", en: "Knees caving in")
        case .torsoTooFarForward: localized(ru: "Корпус слишком наклонён вперёд", en: "Torso leaning too far forward")
        case .hipsSagging: localized(ru: "Таз провисает", en: "Hips sagging")
        case .hipsTooHigh: localized(ru: "Таз поднят слишком высоко", en: "Hips too high")
        case .bodyNotVisible: localized(ru: "Тело не полностью в кадре", en: "Body not fully in the frame")
        }
    }

    /// `false` for setup hints, which say nothing about how the rep was performed.
    public var isTechniqueError: Bool { severity > .info }
}
