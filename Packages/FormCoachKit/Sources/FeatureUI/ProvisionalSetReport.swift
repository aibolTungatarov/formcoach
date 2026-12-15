import Foundation
import FormEngine

// Replaced by stage 4 scoring at integration
func provisionalSetReport(
    exercise: Exercise,
    reps: [FormEngine.RepResult],
    duration: TimeInterval
) -> SetReport {
    SetReport(
        exercise: exercise,
        date: .now,
        duration: duration,
        reps: reps.map { rep in
            let penalty = rep.issues.reduce(0) { total, issue in
                switch issue.severity {
                case .critical: total + 30
                case .warning: total + 20
                case .info: total
                }
            }
            return RepResult(
                number: rep.summary.index,
                score: max(0, 100 - penalty),
                issues: rep.issues.map(\.cue)
            )
        }
    )
}
