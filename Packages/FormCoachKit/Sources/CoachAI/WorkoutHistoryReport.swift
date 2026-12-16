import Foundation
import FormEngine

/// Turns history entries into facts: sent to the model and used by the built-in chat answers and the plan.
struct WorkoutHistoryReport: Sendable {
    struct ExerciseStats: Sendable, Equatable {
        var exercise: Exercise
        var sets: Int
        var reps: Int
        var averageScore: Int
        /// Newer half minus older half of the scores; `nil` while there are too few sets to compare.
        var trend: Int?
        /// Most frequent issue and how many times it occurred.
        var topIssue: String?
        var topIssueCount: Int
    }

    /// How many sets, and how much text, the chat model gets to see.
    static let chatSetLimit = 20
    static let maxChatCharacters = 4_000
    private static let minSetsForTrend = 4

    /// Newest first.
    let entries: [WorkoutHistoryEntry]

    init(entries: [WorkoutHistoryEntry]) {
        self.entries = entries.sorted { $0.date > $1.date }
    }

    var totalReps: Int { entries.reduce(0) { $0 + $1.reps } }
    var averageScore: Int { Self.average(entries.map(\.score)) }

    /// Stats for every exercise that has at least one set, in `Exercise.allCases` order.
    var stats: [ExerciseStats] { Exercise.allCases.compactMap(stats(for:)) }

    func stats(for exercise: Exercise) -> ExerciseStats? {
        let sets = entries.filter { $0.exercise == exercise }
        guard !sets.isEmpty else { return nil }
        var trend: Int?
        if sets.count >= Self.minSetsForTrend {
            let half = sets.count / 2
            trend = Self.average(sets.prefix(half).map(\.score)) - Self.average(sets.suffix(half).map(\.score))
        }
        let top = TemplateCoachService.rankIssues(sets.flatMap(\.issues)).first
        return ExerciseStats(
            exercise: exercise,
            sets: sets.count,
            reps: sets.reduce(0) { $0 + $1.reps },
            averageScore: Self.average(sets.map(\.score)),
            trend: trend,
            topIssue: top?.text,
            topIssueCount: top?.count ?? 0
        )
    }

    private static func average(_ values: [Int]) -> Int {
        guard !values.isEmpty else { return 0 }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    // MARK: - Text

    static var emptyText: String { localized(ru: "Сохранённых подходов пока нет.", en: "No saved sets yet.") }
    static var unavailableText: String { localized(ru: "История тренировок сейчас недоступна.", en: "The workout history is unavailable right now.") }

    /// One line per set, for the language model. The latest set is marked and every set has its time:
    /// with dates alone, the model mixed up the order of sets made on the same day.
    var listText: String {
        guard !entries.isEmpty else { return Self.emptyText }
        return entries.enumerated().map { index, entry in
            let issues = TemplateCoachService.rankIssues(entry.issues)
                .map { "\($0.text) ×\($0.count)" }
                .joined(separator: ", ")
            let time = Self.dateTimeText(entry.date), name = entry.exercise.coachName, reps = CountText.reps(entry.reps)
            return localized(
                ru: "\(index == 0 ? "Последний подход, " : "")\(time): \(name), \(reps), "
                    + "техника \(entry.score) из 100, ошибки: \(issues.isEmpty ? "нет" : issues)",
                en: "\(index == 0 ? "Latest set, " : "")\(time): \(name), \(reps), "
                    + "technique \(entry.score) out of 100, mistakes: \(issues.isEmpty ? "none" : issues)"
            )
        }
        .joined(separator: "\n")
    }

    /// One line per exercise.
    var summaryText: String {
        guard !entries.isEmpty else { return Self.emptyText }
        return stats.map { stat in
            let name = stat.exercise.coachName.capitalizedFirst
            let counts = "\(CountText.sets(stat.sets)), \(CountText.reps(stat.reps))"
            var line = localized(
                ru: "\(name): \(counts), средняя техника \(stat.averageScore) из 100.",
                en: "\(name): \(counts), average technique \(stat.averageScore) out of 100."
            )
            if let trend = stat.trend {
                let comparison = switch trend {
                case 3...: localized(ru: " Последние подходы лучше прежних на \(CountText.points(trend)).", en: " Recent sets are better than earlier ones by \(CountText.points(trend)).")
                case ...(-3): localized(ru: " Последние подходы слабее прежних на \(CountText.points(-trend)).", en: " Recent sets are weaker than earlier ones by \(CountText.points(-trend)).")
                default: localized(ru: " Техника держится на одном уровне.", en: " Technique is holding steady.")
                }
                line += comparison
            }
            if let issue = stat.topIssue {
                line += localized(ru: " Чаще всего: «\(issue.lowercasedFirst)» (\(CountText.times(stat.topIssueCount))).", en: " Most common mistake: \(issue.lowercasedFirst) (\(CountText.times(stat.topIssueCount))).")
            }
            return line
        }
        .joined(separator: "\n")
    }

    static func dateText(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).locale(AppLanguage.current.locale))
    }

    static func dateTimeText(_ date: Date) -> String {
        let time = date.formatted(
            .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(AppLanguage.current.locale)
        )
        return "\(dateText(date)), \(time)"
    }

    // MARK: - Chat

    /// The compact history sent with a chat question. A storage failure becomes text, so the model can
    /// tell the user about it instead of the whole answer failing.
    static func chatContext(from history: any WorkoutHistoryProviding) async throws -> String {
        do {
            let report = WorkoutHistoryReport(entries: try await history.latest(chatSetLimit))
            guard !report.entries.isEmpty else { return emptyText }
            let title = localized(ru: "Подходы, сначала новые:", en: "Sets, newest first:")
            return "\(report.summaryText)\n\n\(title)\n\(report.listText)".truncated(to: maxChatCharacters)
        } catch {
            try rethrowIfCancelled(error)
            return unavailableText
        }
    }
}
