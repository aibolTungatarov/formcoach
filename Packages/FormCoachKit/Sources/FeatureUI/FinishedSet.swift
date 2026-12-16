import Foundation
import FormEngine
import Persistence
import SwiftData

/// Results of a set that has just ended.
struct FinishedSet {
    var exercise: Exercise
    var startedAt: Date
    /// Active time in seconds, without pauses.
    var duration: TimeInterval
    var reps: [FormEngine.RepResult]

    /// Saves the set and returns its report, whose id and score are those of the saved set.
    @MainActor
    func save(in context: ModelContext, endedAt: Date = .now) throws -> SetReport {
        let recorder = WorkoutRecorder(context: context, exercise: exercise, startedAt: startedAt)
        recorder.record(reps.map(FormEvent.repCompleted))
        guard let saved = try recorder.finish(endedAt: endedAt, duration: duration),
              let report = SetReport(snapshot: WorkoutSetSnapshot(saved))
        else { return unsavedReport }
        return report
    }

    /// For showing the results when there is nothing to save or saving failed.
    var unsavedReport: SetReport {
        SetReport(exercise: exercise, date: startedAt, duration: duration, reps: reps)
    }
}
