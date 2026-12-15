import FormEngine

/// A week of training, ready to show.
public struct WeeklyPlan: Sendable, Equatable, Codable {
    public struct Item: Sendable, Equatable, Codable, Identifiable {
        public var exercise: Exercise
        public var sets: Int
        public var reps: Int

        /// An exercise occurs at most once per day.
        public var id: Exercise { exercise }

        public init(exercise: Exercise, sets: Int, reps: Int) {
            self.exercise = exercise
            self.sets = sets
            self.reps = reps
        }
    }

    public struct Day: Sendable, Equatable, Codable, Identifiable {
        /// 1 is Monday, 7 is Sunday.
        public var weekday: Int
        public var focus: String
        public var exercises: [Item]

        public var id: Int { weekday }

        public init(weekday: Int, focus: String, exercises: [Item]) {
            self.weekday = weekday
            self.focus = focus
            self.exercises = exercises
        }
    }

    /// In weekday order, without repeats.
    public var days: [Day]
    /// Rest and safety advice. Always written by the app, never by the model.
    public var note: String
    public var source: SetReview.Source
    /// Set when the model was asked but failed, so this is the built-in plan.
    public var fallbackReason: CoachModelError?
    /// How many past sets the plan takes into account.
    public var historySetCount: Int

    public init(
        days: [Day],
        note: String,
        source: SetReview.Source,
        historySetCount: Int,
        fallbackReason: CoachModelError? = nil
    ) {
        self.days = days
        self.note = note
        self.source = source
        self.historySetCount = historySetCount
        self.fallbackReason = fallbackReason
    }
}

/// What is sane for a level. Both the template and the model's plans stay within these limits.
struct PlanLimits: Sendable, Equatable {
    var days: ClosedRange<Int>
    var sets: ClosedRange<Int>
    var reps: ClosedRange<Int>

    init(level: CoachProfile.Level) {
        switch level {
        case .beginner: (days, sets, reps) = (2...3, 1...3, 5...12)
        case .intermediate: (days, sets, reps) = (2...4, 2...4, 5...15)
        case .advanced: (days, sets, reps) = (2...5, 2...5, 5...20)
        }
    }

    /// Weekdays that spread `count` training days over the week.
    static func schedule(count: Int) -> [Int] {
        switch count {
        case ...1: [1]
        case 2: [1, 4]
        case 3: [1, 3, 5]
        case 4: [1, 2, 4, 6]
        default: [1, 2, 3, 5, 6]
        }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

/// Turns a model's draft into a safe plan.
enum WeeklyPlanValidator {
    static let maxFocusLength = 120

    /// Drops unsupported and repeated exercises and empty days, clamps sets, reps and the number of days.
    /// The app assigns weekdays, so rest days are always sensible.
    /// `nil` if too little is left for a week of training.
    static func validate(_ draft: WeeklyPlanDraft, profile: CoachProfile, historySetCount: Int) -> WeeklyPlan? {
        let limits = PlanLimits(level: profile.level)
        let days = draft.days.compactMap { day -> (focus: String, items: [WeeklyPlan.Item])? in
            var items: [WeeklyPlan.Item] = []
            for item in day.exercises {
                guard let exercise = exercise(named: item.exercise),
                      !items.contains(where: { $0.exercise == exercise }) else { continue }
                items.append(WeeklyPlan.Item(
                    exercise: exercise,
                    sets: item.sets.clamped(to: limits.sets),
                    reps: item.reps.clamped(to: limits.reps)
                ))
            }
            guard let first = items.first else { return nil }
            let focus = day.focus.trimmed
            return (
                focus.isEmpty
                    ? TemplatePlanGenerator.focus(for: first.exercise, goal: profile.goal, topIssue: nil)
                    : focus.truncated(to: maxFocusLength),
                items
            )
        }
        .prefix(limits.days.upperBound)

        guard days.count >= limits.days.lowerBound else { return nil }
        return WeeklyPlan(
            days: zip(PlanLimits.schedule(count: days.count), days).map {
                WeeklyPlan.Day(weekday: $0, focus: $1.focus, exercises: $1.items)
            },
            note: TemplatePlanGenerator.note(for: profile.goal),
            source: .cloud,
            historySetCount: historySetCount
        )
    }

    private static func exercise(named name: String) -> Exercise? {
        if let exercise = Exercise(rawValue: name.trimmed) { return exercise }
        return Exercise.allCases.first { $0.rawValue.lowercased() == name.trimmed.lowercased() }
    }
}
