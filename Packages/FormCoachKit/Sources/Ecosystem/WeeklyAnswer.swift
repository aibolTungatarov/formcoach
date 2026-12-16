import FormEngine
import Foundation
import Persistence
import SwiftData

/// Siri's answer to "How much did I train this week?".
public enum WeeklyAnswer {
    public static func text(for stats: TrainingStats) -> String {
        guard stats.setsThisWeek > 0 else {
            return stats.weekStreak > 0
                ? localized(ru: "На этой неделе тренировок ещё не было. Недель с тренировками подряд до неё: \(stats.weekStreak). Продолжай!", en: "No workouts yet this week. Weeks in a row before it: \(stats.weekStreak). Keep going!")
                : localized(ru: "На этой неделе тренировок ещё не было. Самое время начать!", en: "No workouts yet this week. A good time to start!")
        }
        let sets = stats.setsThisWeek
        let reps = stats.repsThisWeek
        let facts = "\(CountText.sets(sets)), \(CountText.reps(reps)), \(time(stats.durationThisWeek))"
        var text = localized(ru: "На этой неделе: \(facts) активной работы.", en: "This week: \(facts) of active work.")
        if stats.weekStreak > 1 {
            text += localized(
                ru: " Ты тренируешься \(weeks(stats.weekStreak)) подряд.",
                en: " You have trained \(stats.weekStreak) weeks in a row."
            )
        }
        return text
    }

    /// Reads the saved workouts without changing them.
    public static func load(now: Date = .now, calendar: Calendar = .current) throws -> String {
        let container = try PersistenceController.makeReadOnlyContainer()
        let facts = try container.map { try TrainingStats.facts(in: ModelContext($0)) } ?? []
        return text(for: TrainingStats(sets: facts, now: now, calendar: calendar))
    }

    private static func weeks(_ n: Int) -> String {
        "\(n) \(RussianPlural.form(n, one: "неделю", few: "недели", many: "недель"))"
    }

    private static func time(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        guard minutes > 0 else { return localized(ru: "меньше минуты", en: "less than a minute") }
        return CountText.minutes(minutes)
    }
}
