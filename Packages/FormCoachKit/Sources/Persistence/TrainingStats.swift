import Foundation
import SwiftData

/// Numbers for widgets and Siri. A pure function of the sets, the date and the calendar.
public struct TrainingStats: Hashable, Sendable {
    /// The little these numbers need to know about a set.
    public struct SetFact: Hashable, Sendable {
        public var date: Date
        public var reps: Int
        public var duration: TimeInterval

        public init(date: Date, reps: Int, duration: TimeInterval) {
            self.date = date
            self.reps = reps
            self.duration = duration
        }
    }

    /// Calendar weeks in a row with at least one set. Weeks and not days, because rest days are
    /// part of every plan. The current week counts once it has a set and breaks nothing before that.
    public let weekStreak: Int
    public let setsThisWeek: Int
    public let repsThisWeek: Int
    /// Active seconds this week.
    public let durationThisWeek: TimeInterval
    /// For each day of the week, from the calendar's first weekday: whether there was training.
    public let trainedDays: [Bool]
    /// Index of today in `trainedDays`.
    public let todayIndex: Int

    public init(sets: [SetFact], now: Date, calendar: Calendar) {
        let sets = sets.filter { $0.reps > 0 && $0.date <= now }
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let current = sets.filter { $0.date >= weekStart }
        setsThisWeek = current.count
        repsThisWeek = current.reduce(0) { $0 + $1.reps }
        durationThisWeek = current.reduce(0) { $0 + $1.duration }

        func dayIndex(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: weekStart, to: calendar.startOfDay(for: date)).day ?? 0
        }
        let trained = Set(current.map { dayIndex($0.date) })
        trainedDays = (0..<7).map(trained.contains)
        todayIndex = min(max(dayIndex(now), 0), 6)

        let weeks = Set(sets.compactMap { calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start })
        var streak = weeks.contains(weekStart) ? 1 : 0
        var week = weekStart
        while let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: week)
            .flatMap({ calendar.dateInterval(of: .weekOfYear, for: $0)?.start }),
            weeks.contains(previous) {
            streak += 1
            week = previous
        }
        weekStreak = streak
    }

    /// Reads all sets. Call it where `context` lives.
    public static func facts(in context: ModelContext) throws -> [SetFact] {
        var descriptor = FetchDescriptor<ExerciseSet>()
        descriptor.relationshipKeyPathsForPrefetching = [\.reps]
        return try context.fetch(descriptor).map {
            SetFact(date: $0.startedAt, reps: $0.repCount, duration: $0.duration)
        }
    }
}

/// What the Home Screen widget shows and when.
public struct TrainingTimeline: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let date: Date
        /// `nil` when the store can't be read yet, e.g. before the first launch.
        public let stats: TrainingStats?

        public init(date: Date, stats: TrainingStats?) {
            self.date = date
            self.stats = stats
        }
    }

    /// Now and the coming midnight, when "today" and possibly the week change. The app reloads
    /// the widget itself after each set.
    public let entries: [Entry]
    /// When the system should ask again.
    public let refreshDate: Date

    /// - Parameter facts: `nil` when the store can't be read.
    public init(facts: [TrainingStats.SetFact]?, now: Date, calendar: Calendar) {
        let midnight = calendar.nextDate(
            after: now, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime
        ) ?? now.addingTimeInterval(24 * 60 * 60)
        entries = [now, midnight].map { date in
            Entry(date: date, stats: facts.map { TrainingStats(sets: $0, now: date, calendar: calendar) })
        }
        refreshDate = midnight
    }

    /// Reads the store the app shares with its extensions.
    public static func load(now: Date = .now, calendar: Calendar = .current) -> TrainingTimeline {
        let container = try? PersistenceController.makeReadOnlyContainer()
        let facts = container.flatMap { try? TrainingStats.facts(in: ModelContext($0)) }
        return TrainingTimeline(facts: facts, now: now, calendar: calendar)
    }
}
