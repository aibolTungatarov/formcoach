/// Makes the weekly plan with the cloud model when possible, otherwise from the template.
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
            let draft = try await model.generatePlan(for: CoachPlanRequest(
                profile: profile,
                history: WorkoutHistoryReport(entries: entries).summaryText
            ))
            try Task.checkCancellation()
            guard let plan = WeeklyPlanValidator.validate(draft, profile: profile, historySetCount: entries.count)
            else { throw CoachModelError.unavailable }
            return plan
        } catch {
            try rethrowIfCancelled(error)
            var plan = template.makePlan(for: profile, history: entries)
            plan.fallbackReason = CoachModelError(anyError: error)
            return plan
        }
    }
}
