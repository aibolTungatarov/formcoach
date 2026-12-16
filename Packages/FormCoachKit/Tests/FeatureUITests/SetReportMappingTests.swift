import Foundation
import FormEngine
import Persistence
import SwiftData
import Testing
@testable import FeatureUI

@MainActor
@Suite struct SetReportMappingTests {
    private let date = Date(timeIntervalSince1970: 1_750_000_000)

    private func engineReps(_ issues: [[FormIssue]]) -> [FormEngine.RepResult] {
        issues.enumerated().map { offset, issues in
            FormEngine.RepResult(
                summary: RepSummary(index: offset + 1, startTime: Double(offset), endTime: Double(offset) + 1, minMetric: 80),
                issues: issues
            )
        }
    }

    @Test func engineRepsAreMapped() {
        let report = SetReport(
            exercise: .squat, date: date, duration: 12,
            reps: engineReps([[], [.kneesCaveIn, .bodyNotVisible], [.bodyNotVisible]])
        )
        #expect(report.reps.map(\.number) == [1, 2, 3])
        #expect(report.reps.map(\.score) == [100, 65, 100])
        #expect(report.reps.map(\.issues) == [[], ["Колени заваливаются внутрь"], []])
        #expect(report.score == 88)
    }

    @Test func emptySet() {
        let report = SetReport(exercise: .squat, date: date, duration: 0, reps: engineReps([]))
        #expect(report.reps.isEmpty)
        #expect(report.score == 0)
    }

    /// The report shown right after the set and the one opened from history must match.
    @Test func liveAndSavedReportsAreEqual() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let reps = engineReps([[.hipsSagging], [], [.insufficientDepth, .hipsTooHigh], [.hipsTooHigh]])
        let recorder = WorkoutRecorder(context: container.mainContext, exercise: .pushUp, startedAt: date)
        recorder.record(reps.map(FormEvent.repCompleted))
        let set = try #require(try recorder.finish(endedAt: date.addingTimeInterval(20), duration: 15))

        let live = SetReport(id: set.id, exercise: .pushUp, date: date, duration: 15, reps: reps)
        let saved = try #require(SetReport(snapshot: WorkoutSetSnapshot(set)))
        #expect(live == saved)
        #expect(saved.score == set.score)
    }

    @Test func storedScoreWinsOverRecomputedOne() throws {
        let snapshot = WorkoutSetSnapshot(
            id: UUID(), exerciseRawValue: "lunge", date: date, duration: 5, score: 42,
            reps: [.init(index: 1, startTime: 0, duration: 1, score: 90, issueRawValues: ["new1", "new2", "hipsTooHigh"])],
            coachSummary: "Текст"
        )
        let report = try #require(SetReport(snapshot: snapshot))
        #expect(report.id == snapshot.id)
        #expect(report.score == 42)
        #expect(report.coachSummary == "Текст")
        #expect(report.reps.first?.issues == [IssueTitle.unknown, FormIssue.hipsTooHigh.title])
    }

    @Test func unknownExerciseHasNoReport() {
        let snapshot = WorkoutSetSnapshot(
            id: UUID(), exerciseRawValue: "burpee", date: date, duration: 5, score: 42, reps: []
        )
        #expect(SetReport(snapshot: snapshot) == nil)
    }
}

@MainActor
@Suite struct StoreLoaderTests {
    private struct DiskFailure: Error {}

    private func isTemporary(_ loader: StoreLoader) -> Bool? {
        if case .ready(_, let isTemporary) = loader.state { isTemporary } else { nil }
    }

    @Test func failureOffersRetryAndTemporaryStore() throws {
        var diskWorks = false
        let loader = StoreLoader { inMemory in
            if !inMemory, !diskWorks { throw DiskFailure() }
            return try PersistenceController.makeContainer(inMemory: true)
        }
        #expect(isTemporary(loader) == nil)
        loader.retry()
        #expect(isTemporary(loader) == nil)
        loader.continueWithoutHistory()
        #expect(isTemporary(loader) == true)
        diskWorks = true
        loader.retry()
        #expect(isTemporary(loader) == false)
    }
}
