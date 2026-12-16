import FormEngine

/// Deterministic weekly plan: the same profile and history always give the same plan.
public struct TemplatePlanGenerator: Sendable {
    public init() {}

    /// - Parameter history: recent sets in any order. Recurring issues become the focus, the weakest
    ///   exercise comes first, and reps follow the technique score.
    public func makePlan(for profile: CoachProfile, history: [WorkoutHistoryEntry] = []) -> WeeklyPlan {
        let limits = PlanLimits(level: profile.level)
        let report = WorkoutHistoryReport(entries: history)
        let order = Self.order(report)
        let dayCount = Self.dayCount(for: profile).clamped(to: limits.days)
        // With many days a week or little experience, two exercises per session are enough.
        let perDay = profile.level == .beginner || dayCount >= 5 ? 2 : 3

        let days = PlanLimits.schedule(count: dayCount).enumerated().map { index, weekday in
            let start = perDay < order.count ? index * perDay : index
            let exercises = (0..<perDay).map { order[(start + $0) % order.count] }
            return WeeklyPlan.Day(
                weekday: weekday,
                focus: Self.focus(
                    for: exercises[0],
                    goal: profile.goal,
                    topIssue: report.stats(for: exercises[0])?.topIssue
                ),
                exercises: exercises.map { exercise in
                    WeeklyPlan.Item(
                        exercise: exercise,
                        sets: Self.sets(for: profile).clamped(to: limits.sets),
                        reps: Self.reps(exercise, profile: profile, score: report.stats(for: exercise)?.averageScore)
                            .clamped(to: limits.reps)
                    )
                }
            )
        }
        return WeeklyPlan(
            days: days,
            note: Self.note(for: profile.goal),
            source: .template,
            historySetCount: history.count
        )
    }

    /// Weakest technique first; exercises without history keep their usual order at the end.
    private static func order(_ report: WorkoutHistoryReport) -> [Exercise] {
        Exercise.allCases.enumerated()
            .map { (index: $0.offset, exercise: $0.element, score: report.stats(for: $0.element)?.averageScore ?? .max) }
            .sorted { ($0.score, $0.index) < ($1.score, $1.index) }
            .map(\.exercise)
    }

    private static func dayCount(for profile: CoachProfile) -> Int {
        switch (profile.level, profile.goal) {
        case (.beginner, _): 3
        // Strength work needs more recovery.
        case (.intermediate, .strength): 3
        case (.intermediate, _), (.advanced, .strength): 4
        case (.advanced, _): 5
        }
    }

    private static func sets(for profile: CoachProfile) -> Int {
        let base = switch profile.level {
        case .beginner: 2
        case .intermediate: 3
        case .advanced: 4
        }
        return profile.goal == .strength ? base + 1 : base
    }

    private static func reps(_ exercise: Exercise, profile: CoachProfile, score: Int?) -> Int {
        var reps = switch (profile.goal, profile.level) {
        case (.technique, .beginner): 6
        case (.technique, .intermediate), (.strength, .beginner): 8
        case (.technique, .advanced), (.strength, .intermediate), (.fitness, .beginner): 10
        case (.strength, .advanced), (.fitness, .intermediate): 12
        case (.fitness, .advanced): 15
        }
        if exercise == .pushUp, profile.level == .beginner { reps -= 2 }
        switch score {
        case .some(..<70): reps -= 2
        case .some(90...): reps += 2
        default: break
        }
        return reps
    }

    static func focus(for exercise: Exercise, goal: CoachProfile.Goal, topIssue: String?) -> String {
        if let topIssue {
            let tip = TechniqueAdvice.tip(for: topIssue, exercise: exercise)
            return localized(
                ru: "\(topIssue.capitalizedFirst) — исправляем. \(tip)",
                en: "To fix: \(topIssue.lowercasedFirst). \(tip)"
            )
        }
        return switch goal {
        case .technique: localized(ru: "\(exercise.coachName.capitalizedFirst): медленный темп и полная амплитуда.", en: "\(exercise.coachName.capitalizedFirst): slow tempo and full range of motion.")
        case .strength: localized(ru: "\(exercise.coachName.capitalizedFirst): три секунды вниз, уверенно вверх.", en: "\(exercise.coachName.capitalizedFirst): three seconds down, strong on the way up.")
        case .fitness: localized(ru: "\(exercise.coachName.capitalizedFirst): ровный темп и короткий отдых.", en: "\(exercise.coachName.capitalizedFirst): steady tempo and short rests.")
        }
    }

    static func note(for goal: CoachProfile.Goal) -> String {
        let rest = switch goal {
        case .technique: localized(ru: "60–90 секунд", en: "60–90 seconds")
        case .strength: localized(ru: "около двух минут", en: "about two minutes")
        case .fitness: localized(ru: "45–60 секунд", en: "45–60 seconds")
        }
        return localized(
            ru: "Перед тренировкой разомнись 5 минут. Между подходами отдыхай \(rest). \(CoachSafety.planNote)",
            en: "Warm up for 5 minutes before training. Rest for \(rest) between sets. \(CoachSafety.planNote)"
        )
    }
}
