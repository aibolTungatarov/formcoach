import CoachAI
import FormEngine
import Foundation
import Persistence
import SwiftData
import Testing
@testable import FeatureUI

@MainActor
@Suite struct StoredWorkoutHistoryTests {
    private func rep(_ index: Int, _ issues: [FormIssue]) -> FormEvent {
        .repCompleted(FormEngine.RepResult(
            summary: RepSummary(index: index, startTime: Double(index) * 2, endTime: Double(index) * 2 + 1.5, minMetric: 85),
            issues: issues
        ))
    }

    @Test func savedSetsReachTheCoach() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let recorder = WorkoutRecorder(context: container.mainContext, exercise: .squat, startedAt: start)
        recorder.record([rep(1, []), rep(2, [.kneesCaveIn, .bodyNotVisible])])
        let set = try #require(try recorder.finish(endedAt: start + 10, duration: 8))

        let entry = try #require(try await StoredWorkoutHistory(container: container).recentSets(limit: 5).first)
        #expect(entry.id == set.id)
        #expect(entry.exercise == .squat)
        #expect(entry.reps == 2)
        #expect(entry.score == set.score)
        #expect(entry.issues == [FormIssue.kneesCaveIn.title])
        #expect(entry.duration == 8)
    }

    @Test func emptyStoreGivesNoHistory() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        #expect(try await StoredWorkoutHistory(container: container).recentSets(limit: 5).isEmpty)
    }

    @Test func storedTextSkipsEmptyParts() {
        let review = SetReview(summary: "Итог", tips: ["Совет"], encouragement: "", source: .template)
        #expect(review.storedText == "Итог\n• Совет")
    }
}
