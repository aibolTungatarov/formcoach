import Foundation
import FormEngine
import Persistence

/// Numbers behind the progress charts. A pure function of the sets, the date and the calendar.
struct ProgressSummary: Equatable, Sendable {
    struct IssueStat: Identifiable, Equatable, Sendable {
        let title: String
        /// Reps in which the issue occurred.
        let reps: Int

        var id: String { title }
    }

    /// One point of the score trend. Points of neighbouring weeks share a `segment`;
    /// a week without training starts a new one, which leaves a gap in the line.
    struct ScorePoint: Identifiable, Equatable, Sendable {
        let weekStart: Date
        let score: Double
        let segment: Int

        var id: Date { weekStart }
    }

    static let weekCount = 8
    static let maxIssues = 5

    /// Oldest first, always `weekCount` entries; the last one is the current week.
    let weeks: [WeeklyStat]
    /// Most frequent technique errors of these weeks.
    let topIssues: [IssueStat]

    var totalReps: Int { weeks.reduce(0) { $0 + $1.reps } }

    /// Score of the latest week with training.
    var latestScore: Int? { weeks.last { $0.score != nil }?.score.map { Int($0.rounded()) } }

    var scorePoints: [ScorePoint] {
        var segment = 0
        var points: [ScorePoint] = []
        for week in weeks {
            if let score = week.score {
                points.append(ScorePoint(weekStart: week.weekStart, score: score, segment: segment))
            } else {
                segment += 1
            }
        }
        return points
    }

    /// A set belongs to the calendar week it started in. The weekly score is the average of set
    /// scores weighted by reps, so a two-rep set can't outweigh a full one. Sets outside the
    /// shown weeks are ignored.
    init(sets: [WorkoutSetSnapshot], now: Date, calendar: Calendar, weekCount: Int = Self.weekCount) {
        let starts = Self.weekStarts(endingAt: now, calendar: calendar, count: weekCount)
        let visible = Set(starts)
        var setsByWeek: [Date: [WorkoutSetSnapshot]] = [:]
        for set in sets where !set.reps.isEmpty {
            guard let week = calendar.dateInterval(of: .weekOfYear, for: set.date)?.start,
                  visible.contains(week) else { continue }
            setsByWeek[week, default: []].append(set)
        }

        weeks = starts.map { start in
            let sets = setsByWeek[start] ?? []
            let reps = sets.reduce(0) { $0 + $1.reps.count }
            let weighted = sets.reduce(0) { $0 + $1.score * $1.reps.count }
            return WeeklyStat(weekStart: start, reps: reps, score: reps > 0 ? Double(weighted) / Double(reps) : nil)
        }

        var counts: [String: Int] = [:]
        for set in setsByWeek.values.joined() {
            for item in set.issueCounts {
                guard let title = IssueTitle.title(forRawValue: item.rawValue) else { continue }
                counts[title, default: 0] += item.count
            }
        }
        topIssues = counts
            .map { IssueStat(title: $0.key, reps: $0.value) }
            .sorted { ($1.reps, $0.title) < ($0.reps, $1.title) }
            .prefix(Self.maxIssues)
            .map { $0 }
    }

    /// Start of the first shown week: older sets don't have to be loaded.
    static func firstWeekStart(endingAt now: Date, calendar: Calendar) -> Date {
        weekStarts(endingAt: now, calendar: calendar, count: weekCount).first ?? now
    }

    private static func weekStarts(endingAt now: Date, calendar: Calendar, count: Int) -> [Date] {
        guard count > 0, let current = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        return (0..<count).reversed().compactMap { weeksAgo in
            // Normalize after the shift: a week may not start at midnight on a DST change.
            calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: current)
                .flatMap { calendar.dateInterval(of: .weekOfYear, for: $0)?.start }
        }
    }
}
