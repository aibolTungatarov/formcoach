import FormEngine
import Foundation
import Persistence
import Synchronization
import Testing
import WorkoutLink
@testable import Ecosystem

private let start = Date(timeIntervalSince1970: 1_750_000_000)

private func makeSession(
    _ sets: [(Exercise, TimeInterval)], id: UUID = UUID(), length: TimeInterval = 600
) -> WorkoutSessionSnapshot {
    WorkoutSessionSnapshot(id: id, startedAt: start, endedAt: start + length, sets: sets.map { exercise, duration in
        WorkoutSetSnapshot(
            id: UUID(), exerciseRawValue: exercise.rawValue, date: start, duration: duration, score: 90,
            reps: [.init(index: 1, startTime: 0, duration: 2, score: 90, issueRawValues: [])]
        )
    })
}

@Suite struct HealthWorkoutTests {
    @Test func energyCountsActiveTimeOnly() throws {
        let workout = try #require(HealthWorkout(
            session: makeSession([(.squat, 60), (.pushUp, 120)]), bodyMass: 80
        ))
        // (5 - 1) * 80 / 60 + (3.8 - 1) * 80 * 2 / 60
        #expect(abs(workout.kilocalories - 12.8) < 0.001)
        #expect(workout.start == start)
        #expect(workout.end == start + 600)
    }

    @Test func everySetMakesANewVersionOfTheSameWorkout() throws {
        let id = UUID()
        let first = try #require(HealthWorkout(session: makeSession([(.squat, 60)], id: id), bodyMass: nil))
        let second = try #require(HealthWorkout(session: makeSession([(.squat, 60), (.squat, 60)], id: id), bodyMass: nil))
        #expect(first.id == second.id)
        #expect(first.version < second.version)
    }

    @Test(arguments: [nil, 0, 5000, Double.nan]) func implausibleMassIsReplaced(mass: Double?) throws {
        let session = makeSession([(.squat, 60)])
        #expect(HealthWorkout(session: session, bodyMass: mass)
            == HealthWorkout(session: session, bodyMass: HealthWorkout.defaultBodyMass))
    }

    @Test func emptyWorkoutIsNotSaved() {
        #expect(HealthWorkout(session: makeSession([]), bodyMass: 70) == nil)
    }

    @Test func intervalIsNeverEmpty() throws {
        let workout = try #require(HealthWorkout(session: makeSession([(.squat, 0)], length: 0), bodyMass: 70))
        #expect(workout.end > workout.start)
    }
}

private final class FakeHealthStore: HealthStoring {
    struct State {
        var isAvailable = true
        var grantsAccess = true
        var isAuthorized = false
        var sheetError = false
        var saveError = false
        var requests = 0
        var saved: [HealthWorkout] = []
    }

    let state: Mutex<State>

    init(_ configure: (inout State) -> Void = { _ in }) {
        var state = State()
        configure(&state)
        self.state = Mutex(state)
    }

    var isAvailable: Bool { state.withLock { $0.isAvailable } }
    var saved: [HealthWorkout] { state.withLock { $0.saved } }
    var requests: Int { state.withLock { $0.requests } }

    func requestAuthorization() async throws {
        try state.withLock {
            $0.requests += 1
            if $0.sheetError { throw CocoaError(.userCancelled) }
            $0.isAuthorized = $0.grantsAccess
        }
    }

    func canSaveWorkouts() -> Bool { state.withLock { $0.isAuthorized } }
    func latestBodyMass() async -> Double? { 60 }

    func save(_ workout: HealthWorkout) async throws {
        try state.withLock {
            if $0.saveError { throw CocoaError(.fileWriteUnknown) }
            $0.saved.append(workout)
        }
    }

    func startWatchApp() async throws {}
}

@MainActor
@Suite struct HealthSyncTests {
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    private func sync(_ store: FakeHealthStore) -> HealthSync { HealthSync(store: store, defaults: defaults) }

    @Test func nothingHappensBeforeConsent() async {
        let store = FakeHealthStore()
        let sync = sync(store)
        #expect(sync.status == .undecided)
        await sync.save(makeSession([(.squat, 60)]))
        #expect(store.requests == 0)
        #expect(store.saved.isEmpty)
    }

    @Test func enablingAsksAndSavesTheCurrentWorkout() async {
        let store = FakeHealthStore()
        let sync = sync(store)
        let session = makeSession([(.squat, 60)])
        await sync.enable(saving: session)
        #expect(sync.status == .on)
        #expect(store.saved == [HealthWorkout(session: session, bodyMass: 60)])
        // The choice survives a restart.
        #expect(self.sync(store).status == .on)
    }

    @Test func refusalInTheSystemSheet() async {
        let store = FakeHealthStore { $0.grantsAccess = false }
        let sync = sync(store)
        await sync.enable(saving: makeSession([(.squat, 60)]))
        #expect(sync.status == .denied)
        #expect(store.saved.isEmpty)
        // Allowed later in the Health app.
        store.state.withLock { $0.isAuthorized = true }
        sync.refresh()
        #expect(sync.status == .on)
    }

    @Test func notNowIsRemembered() async {
        let store = FakeHealthStore()
        let sync = sync(store)
        sync.disable()
        #expect(sync.status == .off)
        await sync.save(makeSession([(.squat, 60)]))
        #expect(store.saved.isEmpty)
        #expect(self.sync(store).status == .off)
    }

    @Test func withoutHealth() async {
        let store = FakeHealthStore { $0.isAvailable = false }
        let sync = sync(store)
        await sync.enable(saving: makeSession([(.squat, 60)]))
        #expect(sync.status == .unavailable)
        #expect(store.requests == 0)
    }

    @Test func failuresAreReportedAndRecovered() async {
        let store = FakeHealthStore { $0.sheetError = true }
        let sync = sync(store)
        await sync.enable()
        #expect(sync.status == .undecided)
        #expect(sync.hasFailed)

        store.state.withLock { $0.sheetError = false; $0.saveError = true }
        await sync.enable(saving: makeSession([(.squat, 60)]))
        #expect(sync.hasFailed)
        store.state.withLock { $0.saveError = false }
        await sync.save(makeSession([(.squat, 60)]))
        #expect(!sync.hasFailed)
        #expect(store.saved.count == 1)
    }
}

private func state(
    _ exercise: Exercise = .squat, reps: Int = 0, phase: LiveWorkoutState.Phase = .active, elapsed: TimeInterval = 0
) -> LiveWorkoutState {
    LiveWorkoutState(exercise: exercise, setNumber: 1, reps: reps, phase: phase, elapsed: elapsed, measuredAt: start)
}

private final class RecordingSink: WorkoutStateSink {
    var received: [LiveWorkoutState?] = []
    func update(_ state: LiveWorkoutState?) { received.append(state) }
}

private final class FakeActivityHost: LiveActivityHost {
    enum Call: Equatable {
        case start(LiveWorkoutState), update(LiveWorkoutState), end(LiveWorkoutState?)
    }

    let calls = Mutex<[Call]>([])

    func start(_ state: LiveWorkoutState) async throws { calls.withLock { $0.append(.start(state)) } }
    func update(_ state: LiveWorkoutState) async { calls.withLock { $0.append(.update(state)) } }
    func end(_ state: LiveWorkoutState?) async { calls.withLock { $0.append(.end(state)) } }
}

@MainActor
@Suite struct BroadcastTests {
    @Test func repeatedStatesAreSentOnce() {
        let sink = RecordingSink()
        let broadcaster = WorkoutBroadcaster(sinks: [sink])
        broadcaster.send(nil)
        broadcaster.send(state(elapsed: 1))
        broadcaster.send(state(elapsed: 2))
        broadcaster.send(state(reps: 1, elapsed: 3))
        broadcaster.send(nil)
        broadcaster.send(nil)
        #expect(sink.received.map { $0?.reps } == [0, 1, nil])
    }

    @Test(.timeLimit(.minutes(1))) func activityFollowsTheSetInOrder() async throws {
        let host = FakeActivityHost()
        let controller = LiveActivityController(host: host)
        let finished = state(reps: 1, phase: .finished(score: 90))
        controller.update(state())
        controller.update(state(reps: 1))
        controller.update(finished)
        // Leaving the report must not remove the result from the Lock Screen.
        controller.update(nil)
        controller.update(state())
        while host.calls.withLock({ $0.count }) < 5 { try await Task.sleep(for: .milliseconds(2)) }
        #expect(host.calls.withLock { $0 } == [
            .end(nil), // what a killed app has left
            .start(state()), .update(state(reps: 1)), .end(finished), .start(state()),
        ])
    }

    @Test func activityDecisions() {
        typealias Controller = LiveActivityController
        let resting = state(reps: 5, phase: .resting(until: start + 60))
        #expect(Controller.command(for: resting, shown: state(reps: 5)) == .update(resting))
        #expect(Controller.command(for: nil, shown: state()) == .end(nil))
        #expect(Controller.command(for: nil, shown: nil) == nil)
        #expect(Controller.command(for: state(phase: .finished(score: 1)), shown: nil) == nil)
        // The exercise can't change within an activity.
        #expect(Controller.command(for: state(.lunge), shown: state()) == .start(state(.lunge)))
    }
}

@Suite struct WeeklyAnswerTests {
    private func answer(_ daysAgo: [Double], reps: Int = 12, duration: TimeInterval = 40) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        // `start` is a Sunday, so the week began six days earlier.
        return WeeklyAnswer.text(for: TrainingStats(
            sets: daysAgo.map { .init(date: start - $0 * 86_400, reps: reps, duration: duration) },
            now: start, calendar: calendar
        ))
    }

    @Test func answers() {
        #expect(answer([0, 1]) == "На этой неделе: 2 подхода, 24 повторения, 1 минута активной работы.")
        #expect(answer([0, 8, 15], reps: 1, duration: 10)
            == "На этой неделе: 1 подход, 1 повторение, меньше минуты активной работы. Ты тренируешься 3 недели подряд.")
        #expect(answer([]) == "На этой неделе тренировок ещё не было. Самое время начать!")
        #expect(answer([8]) == "На этой неделе тренировок ещё не было. Недель с тренировками подряд до неё: 1. Продолжай!")
    }
}
