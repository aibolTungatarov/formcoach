/// Makes the weekly plan with the on-device model when possible, otherwise from the template.
public struct CoachPlanService: Sendable {
    static let historyLimit = 30

    private let model: any CoachLanguageModel
    private let template = TemplatePlanGenerator()

    public init(model: any CoachLanguageModel = CoachModelFactory.make()) {
        self.model = model
    }

    /// Throws only `CancellationError`. Unreadable history counts as empty.
    public func makePlan(
        for profile: CoachProfile,
        history: any WorkoutHistoryProviding
    ) async throws -> WeeklyPlan {
        var entries: [WorkoutHistoryEntry] = []
        do {
            entries = try await history.latest(Self.historyLimit)
            try Task.checkCancellation()
        } catch {
            try rethrowIfCancelled(error)
        }

        guard model.status == .ready else { return template.makePlan(for: profile, history: entries) }
        do {
            let draft = try await model.generatePlan(
                instructions: Self.instructions,
                prompt: Self.prompt(for: profile, history: entries)
            )
            try Task.checkCancellation()
            return WeeklyPlanValidator.validate(draft, profile: profile, historySetCount: entries.count)
                ?? template.makePlan(for: profile, history: entries)
        } catch {
            try rethrowIfCancelled(error)
            return template.makePlan(for: profile, history: entries)
        }
    }

    static let instructions = """
        Ты — персональный тренер в приложении FormCoach. Составляешь план тренировок на неделю \
        с собственным весом. Доступны только приседания, отжимания и выпады. \
        Пиши только на русском языке, кратко. \(CoachSafety.modelRule)
        """

    static func prompt(for profile: CoachProfile, history: [WorkoutHistoryEntry]) -> String {
        let limits = PlanLimits(level: profile.level)
        return """
            \(profile.promptText)
            Тренировочных дней: от \(limits.days.lowerBound) до \(limits.days.upperBound).
            Подходов в упражнении: от \(limits.sets.lowerBound) до \(limits.sets.upperBound).
            Повторений в подходе: от \(limits.reps.lowerBound) до \(limits.reps.upperBound).
            История тренировок:
            \(WorkoutHistoryReport(entries: history).summaryText)

            Составь план на неделю. Больше внимания удели упражнениям со слабой техникой.
            """
    }
}
