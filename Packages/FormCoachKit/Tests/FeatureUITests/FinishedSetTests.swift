import FormEngine
import Foundation
import Persistence
import SwiftData
import Testing
@testable import FeatureUI

@MainActor
@Suite struct FinishedSetTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func finishedSet(reps: [[FormIssue]]) -> FinishedSet {
        FinishedSet(
            exercise: .squat,
            startedAt: start,
            duration: 12,
            reps: reps.enumerated().map { offset, issues in
                FormEngine.RepResult(
                    summary: RepSummary(index: offset + 1, startTime: Double(offset) * 3, endTime: Double(offset) * 3 + 2, minMetric: 80),
                    issues: issues
                )
            }
        )
    }

    @Test func reportMatchesTheSavedSet() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let set = finishedSet(reps: [[], [.kneesCaveIn]])
        let report = try set.save(in: container.mainContext, endedAt: start + 15)

        let saved = try #require(try WorkoutRepository(context: container.mainContext).recentSets().first)
        #expect(saved.id == report.id)
        #expect(saved.score == report.score)
        #expect(saved.date == start)
        #expect(report.duration == 12)
        #expect(report.reps.map(\.issues) == [[], [FormIssue.kneesCaveIn.title]])
        #expect(report.score == set.unsavedReport.score)
    }

    @Test func emptySetIsNotSaved() throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let report = try finishedSet(reps: []).save(in: container.mainContext, endedAt: start + 15)
        #expect(report.reps.isEmpty)
        #expect(try WorkoutRepository(context: container.mainContext).recentSets().isEmpty)
    }

    /// The whole path: demo athlete -> analyzer -> session -> store -> report.
    @Test(.timeLimit(.minutes(1))) func demoSetEndsUpInTheStore() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let session = LiveWorkoutSession(exercise: .squat) { _ in DemoPoseProvider(exercise: .squat) }
        session.start()
        while session.repCount < 1 { try await Task.sleep(for: .milliseconds(50)) }
        session.stop()

        let startedAt = try #require(session.startedAt)
        let set = FinishedSet(exercise: .squat, startedAt: startedAt, duration: session.elapsed, reps: session.completedReps)
        let report = try set.save(in: container.mainContext)
        let saved = try #require(try WorkoutRepository(context: container.mainContext).set(id: report.id))
        #expect(saved.reps.count == session.repCount)
        #expect(saved.duration == session.elapsed)
    }
}
