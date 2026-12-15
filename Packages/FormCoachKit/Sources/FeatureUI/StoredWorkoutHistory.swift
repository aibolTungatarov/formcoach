import CoachAI
import FormEngine
import Foundation
import Persistence
import SwiftData

/// Gives the coach read access to saved sets, so CoachAI doesn't depend on Persistence.
@MainActor
final class StoredWorkoutHistory: WorkoutHistoryProviding {
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    func recentSets(limit: Int) async throws -> [WorkoutHistoryEntry] {
        try WorkoutRepository(context: container.mainContext)
            .recentSets(limit: limit)
            .compactMap(WorkoutHistoryEntry.init(snapshot:))
    }
}

extension WorkoutHistoryEntry {
    /// `nil` when the set's exercise is unknown to this app version.
    init?(snapshot: WorkoutSetSnapshot) {
        // SetReport already drops setup hints and turns issues into Russian titles.
        guard let report = SetReport(snapshot: snapshot) else { return nil }
        self.init(
            id: report.id,
            date: report.date,
            exercise: report.exercise,
            reps: report.reps.count,
            score: report.score,
            issues: report.reps.flatMap(\.issues),
            duration: report.duration
        )
    }
}

extension SetReview {
    /// Plain text stored with the set and shown when an old report is opened.
    var storedText: String {
        ([summary] + tips.map { "• \($0)" } + [encouragement])
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
