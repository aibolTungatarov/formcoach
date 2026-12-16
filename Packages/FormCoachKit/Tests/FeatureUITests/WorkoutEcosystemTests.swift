import Ecosystem
import FormEngine
import Foundation
import Persistence
import PoseKit
import SwiftData
import Testing
import WorkoutLink
@testable import FeatureUI

@MainActor
@Suite struct WorkoutRouterTests {
    @Test func opensTheExercise() {
        let router = WorkoutRouter()
        router.tab = .coach
        router.startWorkout(.lunge)
        #expect(router.tab == .workout)
        #expect(router.path == [.lunge])
        router.startWorkout(.squat)
        #expect(router.path == [.squat])
    }

    @Test func setWithRepsIsNotThrownAway() {
        let router = WorkoutRouter()
        router.startWorkout(.squat)
        router.hasUnsavedReps = true
        router.tab = .progress
        router.startWorkout(.pushUp)
        #expect(router.path == [.squat])
        #expect(router.tab == .workout)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1))) struct WorkoutEcosystemTests {
    @Test func liveStateFollowsTheSession() async throws {
        let session = LiveWorkoutSession(
            exercise: .squat, makeProvider: { _ in DemoPoseProvider(exercise: .squat) }, waitsForStartPose: true
        )
        func live(score: Int? = nil, restEnd: Date? = nil, isInBackground: Bool = false) -> LiveWorkoutState? {
            session.liveState(score: score, restEnd: restEnd, isInBackground: isInBackground)
        }
        #expect(live() == nil)
        session.start(number: 2)
        while session.phase != .positioning { try await Task.sleep(for: .milliseconds(2)) }
        #expect(live()?.phase == .preparing)
        session.startCounting()
        #expect(live()?.phase == .active)
        #expect(live()?.setNumber == 2)
        #expect(live(isInBackground: true)?.phase == .paused)
        session.pause()
        #expect(live()?.phase == .paused)
        session.stop()
        #expect(live()?.phase == .paused)
        #expect(live(score: 87)?.phase == .finished(score: 87))
        let restEnd = Date.now + 60
        #expect(live(score: 87, restEnd: restEnd)?.phase == .resting(until: restEnd))
    }

    @Test func widgetsReloadOnlyForSavedSets() async throws {
        let container = try PersistenceController.makeContainer(inMemory: true)
        var reloads = 0
        let ecosystem = WorkoutEcosystem(health: HealthSync(store: UnavailableHealthStore())) { reloads += 1 }
        let set = FinishedSet(exercise: .squat, startedAt: .now, duration: 5, reps: [
            FormEngine.RepResult(summary: RepSummary(index: 1, startTime: 0, endTime: 2, minMetric: 80), issues: []),
        ])
        await ecosystem.setWasSaved(set.unsavedReport.id, in: container.mainContext)
        #expect(reloads == 0)
        let report = try set.save(in: container.mainContext)
        await ecosystem.setWasSaved(report.id, in: container.mainContext)
        #expect(reloads == 1)
    }
}
