import FormEngine
import Testing
@testable import CoachAI

@Suite struct WeeklyPlanTests {
    private typealias Draft = WeeklyPlanDraft

    static let profiles = CoachProfile.Goal.allCases.flatMap { goal in
        CoachProfile.Level.allCases.map { CoachProfile(goal: goal, level: $0) }
    }

    private static func expectSane(_ plan: WeeklyPlan, for profile: CoachProfile) {
        let limits = PlanLimits(level: profile.level)
        #expect(limits.days.contains(plan.days.count))
        #expect(plan.days.map(\.weekday) == Array(Set(plan.days.map(\.weekday))).sorted())
        #expect(plan.days.allSatisfy { (1...7).contains($0.weekday) && !$0.focus.isEmpty && !$0.exercises.isEmpty })
        for day in plan.days {
            #expect(Set(day.exercises.map(\.exercise)).count == day.exercises.count)
            #expect(day.exercises.allSatisfy { limits.sets.contains($0.sets) && limits.reps.contains($0.reps) })
        }
        #expect(plan.note.contains("врачу"))
    }

    // MARK: - Template

    @Test(arguments: profiles)
    func templateIsSaneForEveryProfile(profile: CoachProfile) {
        let plan = TemplatePlanGenerator().makePlan(for: profile)
        Self.expectSane(plan, for: profile)
        #expect(plan.source == .template)
        #expect(plan.historySetCount == 0)
        #expect(Set(plan.days.flatMap(\.exercises).map(\.exercise)) == Set(Exercise.allCases))
        #expect(plan == TemplatePlanGenerator().makePlan(for: profile))
    }

    @Test func profilesGiveDifferentPlans() {
        let plans = Self.profiles.map { TemplatePlanGenerator().makePlan(for: $0) }
        for (index, plan) in plans.enumerated() {
            #expect(!plans.dropFirst(index + 1).contains(plan))
        }
    }

    @Test func weakestExerciseAndItsIssueComeFirst() throws {
        let history: [WorkoutHistoryEntry] = [
            .make(day: 0, .squat, score: 92),
            .make(day: 1, .lunge, score: 55, issues: ["корпус наклоняется вперёд"]),
        ]
        let profile = CoachProfile(goal: .fitness, level: .intermediate)
        let plan = TemplatePlanGenerator().makePlan(for: profile, history: history)
        Self.expectSane(plan, for: profile)
        let first = try #require(plan.days.first)
        #expect(first.exercises.first?.exercise == .lunge)
        #expect(first.focus.hasPrefix("Корпус наклоняется вперёд"))
        #expect(plan.historySetCount == 2)

        // Fewer reps for poor technique, more for excellent, unchanged without history.
        let reps = Dictionary(uniqueKeysWithValues: first.exercises.map { ($0.exercise, $0.reps) })
        #expect(reps == [.lunge: 10, .squat: 14, .pushUp: 12])
    }

    // MARK: - Validation

    @Test func validationClampsAndFilters() throws {
        let draft = Draft(days: [
            .init(focus: " ", exercises: [
                .init(exercise: "PushUp", sets: 99, reps: 1000),
                .init(exercise: "pushUp", sets: 1, reps: 1),
                .init(exercise: "deadlift", sets: 3, reps: 8),
            ]),
            .init(focus: "Становая", exercises: [.init(exercise: "deadlift", sets: 3, reps: 8)]),
            .init(focus: String(repeating: "а", count: 500), exercises: [.init(exercise: "squat", sets: -1, reps: 0)]),
        ])
        let profile = CoachProfile(goal: .strength, level: .beginner)
        let plan = try #require(WeeklyPlanValidator.validate(draft, profile: profile, historySetCount: 4))
        Self.expectSane(plan, for: profile)
        #expect(plan.days.map(\.weekday) == [1, 4])
        #expect(plan.days[0].exercises == [.init(exercise: .pushUp, sets: 3, reps: 12)])
        #expect(plan.days[1].exercises == [.init(exercise: .squat, sets: 1, reps: 5)])
        #expect(plan.days[1].focus.count == WeeklyPlanValidator.maxFocusLength)
        #expect(plan.source == .cloud)
        #expect(plan.historySetCount == 4)
    }

    @Test func validationLimitsTheNumberOfDays() throws {
        let day = Draft.Day(focus: "Техника", exercises: [.init(exercise: "lunge", sets: 3, reps: 8)])
        for profile in Self.profiles {
            let plan = try #require(WeeklyPlanValidator.validate(
                Draft(days: Array(repeating: day, count: 12)), profile: profile, historySetCount: 0
            ))
            Self.expectSane(plan, for: profile)
        }
        #expect(WeeklyPlanValidator.validate(Draft(days: [day]), profile: CoachProfile(), historySetCount: 0) == nil)
        #expect(WeeklyPlanValidator.validate(Draft(days: []), profile: CoachProfile(), historySetCount: 0) == nil)
    }

    // MARK: - Service

    private static let goodDraft = Draft(days: Array(
        repeating: .init(focus: "Глубина", exercises: [.init(exercise: "squat", sets: 3, reps: 8)]), count: 3
    ))

    @Test func usesTheModelAndTellsItTheFacts() async throws {
        let model = FakeModel(plan: { Self.goodDraft })
        let history = FakeHistory([.make(.pushUp, score: 64)])
        let plan = try await CoachPlanService(model: model)
            .makePlan(for: CoachProfile(goal: .strength, level: .advanced), history: history)
        #expect(plan.source == .cloud)
        #expect(plan.fallbackReason == nil)
        let request = try #require(model.log.plans.first)
        #expect(request.profile == CoachProfile(goal: .strength, level: .advanced))
        #expect(request.history.contains("средняя техника 64 из 100"))
        #expect(history.requestedLimits == [CoachPlanService.historyLimit])
    }

    @Test func fallsBackWhenTheModelCannotHelp() async throws {
        let cases: [(FakeModel, CoachModelError?)] = [
            (FakeModel(status: .notConfigured, plan: { Self.goodDraft }), nil),
            (FakeModel(plan: { throw CoachModelError.offline }), .offline),
            (FakeModel(plan: { throw CoachModelError.refused }), .refused),
            (FakeModel(plan: { Draft(days: []) }), .unavailable),
        ]
        for (model, reason) in cases {
            let plan = try await CoachPlanService(model: model).makePlan(for: CoachProfile(), history: EmptyWorkoutHistory())
            var expected = TemplatePlanGenerator().makePlan(for: CoachProfile())
            expected.fallbackReason = reason
            #expect(plan == expected)
        }
    }

    @Test func unreadableHistoryStillGivesAPlan() async throws {
        let plan = try await CoachPlanService(model: UnavailableCoachModel())
            .makePlan(for: CoachProfile(), history: FakeHistory(failure: FakeError()))
        #expect(plan.historySetCount == 0)
    }

    @Test func cancellationPropagates() async {
        let started = Gate()
        let model = FakeModel(plan: {
            started.open()
            try await waitForCancellation()
            return Self.goodDraft
        })
        let task = Task {
            try await CoachPlanService(model: model).makePlan(for: CoachProfile(), history: EmptyWorkoutHistory())
        }
        await started.wait()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func profileReadsStoredValues() {
        #expect(CoachProfile(goalRawValue: "strength", levelRawValue: "advanced") == CoachProfile(goal: .strength, level: .advanced))
        #expect(CoachProfile(goalRawValue: "?", levelRawValue: "") == CoachProfile(goal: .technique, level: .beginner))
    }
}
