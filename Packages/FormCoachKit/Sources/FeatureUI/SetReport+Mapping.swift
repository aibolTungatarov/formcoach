import Foundation
import FormEngine
import Persistence

extension RepResult {
    /// Shows only technique errors: setup hints don't affect the score and aren't the rep's fault.
    init(number: Int, score: Int, issueRawValues: [String]) {
        var titles: [String] = []
        for raw in issueRawValues {
            guard let title = IssueTitle.title(forRawValue: raw), !titles.contains(title) else { continue }
            titles.append(title)
        }
        self.init(number: number, score: score, issues: titles)
    }
}

enum IssueTitle {
    /// Shown for issues saved by a newer app version.
    static var unknown: String { String(localized: "Другое замечание") }

    /// `nil` for setup hints, which are not technique errors.
    static func title(forRawValue raw: String) -> String? {
        guard let issue = FormIssue(rawValue: raw) else { return unknown }
        return issue.isTechniqueError ? issue.title : nil
    }
}

extension SetReport {
    /// Report for reps that just came from FormEngine. Scores match what `WorkoutRecorder` stores.
    public init(
        id: UUID = UUID(),
        exercise: Exercise,
        date: Date,
        duration: TimeInterval,
        reps: [FormEngine.RepResult]
    ) {
        self.init(
            id: id,
            exercise: exercise,
            date: date,
            duration: duration,
            reps: reps.enumerated().map { offset, rep in
                RepResult(
                    number: offset + 1,
                    score: TechniqueScoring.score(rep: rep),
                    issueRawValues: rep.issues.map(\.rawValue)
                )
            },
            score: TechniqueScoring.score(reps: reps)
        )
    }

    /// Report for a saved set; `nil` if its exercise is unknown to this app version.
    public init?(snapshot: WorkoutSetSnapshot) {
        guard let exercise = snapshot.exercise else { return nil }
        self.init(
            id: snapshot.id,
            exercise: exercise,
            date: snapshot.date,
            duration: snapshot.duration,
            reps: snapshot.reps.map {
                RepResult(number: $0.index, score: $0.score, issueRawValues: $0.issueRawValues)
            },
            score: snapshot.score,
            coachSummary: snapshot.coachSummary
        )
    }
}
