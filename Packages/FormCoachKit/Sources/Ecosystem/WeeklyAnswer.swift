import FormEngine
import Foundation
import Persistence
import SwiftData

/// Siri's answer to "How much did I train this week?".
public enum WeeklyAnswer {
    public static func text(for stats: TrainingStats) -> String {
        guard stats.setsThisWeek > 0 else {
            return stats.weekStreak > 0
                ? "На этой неделе тренировок ещё не было. Недель с тренировками подряд до неё: \(stats.weekStreak). Продолжай!"
                : "На этой неделе тренировок ещё не было. Самое время начать!"
        }
        let sets = stats.setsThisWeek
        let reps = stats.repsThisWeek
        let setsText = "\(sets) \(RussianPlural.form(sets, one: "подход", few: "подхода", many: "подходов"))"
        var text = "На этой неделе: \(setsText), \(reps) \(RussianPlural.reps(reps)), \(time(stats.durationThisWeek)) активной работы."
        if stats.weekStreak > 1 { text += " Ты тренируешься \(weeks(stats.weekStreak)) подряд." }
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
        guard minutes > 0 else { return "меньше минуты" }
        return "\(minutes) \(RussianPlural.form(minutes, one: "минута", few: "минуты", many: "минут"))"
    }
}
