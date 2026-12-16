import Foundation
import FormEngine
import Persistence
import Testing
@testable import FeatureUI

@Suite struct ProgressSummaryTests {
    private static func calendar(_ zone: String, firstWeekday: Int = 2) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private let calendar = Self.calendar("Asia/Almaty")

    private func date(_ text: String, _ calendar: Calendar? = nil) throws -> Date {
        let style = Date.ISO8601FormatStyle(timeZone: (calendar ?? self.calendar).timeZone)
            .year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false)
        return try Date(text, strategy: style)
    }

    private func set(_ date: Date, reps: Int = 10, score: Int = 80, issues: [String] = []) -> WorkoutSetSnapshot {
        WorkoutSetSnapshot(
            id: UUID(), exerciseRawValue: "squat", date: date, duration: 30, score: score,
            reps: (0..<reps).map {
                .init(index: $0 + 1, startTime: 0, duration: 2, score: score, issueRawValues: issues)
            }
        )
    }

    @Test func emptyHistoryHasZeroRepsAndNoScore() throws {
        let summary = ProgressSummary(sets: [], now: try date("2026-03-18 12:00:00"), calendar: calendar)
        #expect(summary.weeks.count == 8)
        #expect(summary.weeks.allSatisfy { $0.reps == 0 && $0.score == nil })
        #expect(summary.weeks.last?.weekStart == (try date("2026-03-16 00:00:00")))
        #expect(summary.weeks.first?.weekStart == (try date("2026-01-26 00:00:00")))
        #expect(summary.totalReps == 0)
        #expect(summary.latestScore == nil)
        #expect(summary.scorePoints.isEmpty)
        #expect(summary.topIssues.isEmpty)
    }

    @Test func weekBoundaries() throws {
        let sets = [
            set(try date("2026-03-15 23:59:59"), reps: 1),  // last second of the previous week
            set(try date("2026-03-16 00:00:00"), reps: 2),  // first second of the current week
            set(try date("2026-03-22 23:59:59"), reps: 4),
            set(try date("2026-03-23 00:00:00"), reps: 8),  // next week: not shown
            set(try date("2026-01-26 00:00:00"), reps: 16), // first shown week
            set(try date("2026-01-25 23:59:59"), reps: 32), // too old
        ]
        let summary = ProgressSummary(sets: sets, now: try date("2026-03-18 12:00:00"), calendar: calendar)
        #expect(summary.weeks.map(\.reps) == [16, 0, 0, 0, 0, 0, 1, 6])
    }

    @Test func timeZoneAndFirstWeekdayDecideTheWeek() throws {
        // Monday 02:00 in Almaty is still Sunday in UTC.
        let moment = try date("2026-03-16 02:00:00")
        let now = try date("2026-03-18 12:00:00")
        let sets = [set(moment)]
        #expect(ProgressSummary(sets: sets, now: now, calendar: calendar).weeks.suffix(2).map(\.reps) == [0, 10])
        let utc = Self.calendar("UTC")
        #expect(ProgressSummary(sets: sets, now: now, calendar: utc).weeks.suffix(2).map(\.reps) == [10, 0])
        let sundayFirst = Self.calendar("UTC", firstWeekday: 1)
        #expect(ProgressSummary(sets: sets, now: now, calendar: sundayFirst).weeks.suffix(2).map(\.reps) == [0, 10])
    }

    @Test func daylightSavingChangeAndNewYear() throws {
        let berlin = Self.calendar("Europe/Berlin")
        // Clocks go forward on 29 March 2026.
        let spring = ProgressSummary(
            sets: [set(try date("2026-03-29 23:30:00", berlin), reps: 3), set(try date("2026-03-30 00:30:00", berlin), reps: 5)],
            now: try date("2026-04-01 12:00:00", berlin), calendar: berlin
        )
        #expect(spring.weeks.suffix(2).map(\.reps) == [3, 5])

        let newYear = ProgressSummary(
            sets: [set(try date("2025-12-31 12:00:00", berlin), reps: 3), set(try date("2026-01-02 12:00:00", berlin), reps: 5)],
            now: try date("2026-01-03 12:00:00", berlin), calendar: berlin
        )
        #expect(newYear.weeks.suffix(2).map(\.reps) == [0, 8])
        #expect(Set(newYear.weeks.map(\.weekStart)).count == 8)
    }

    @Test func weeklyScoreIsWeightedByRepsAndGapsSplitTheLine() throws {
        let sets = [
            set(try date("2026-03-17 10:00:00"), reps: 9, score: 100),
            set(try date("2026-03-17 11:00:00"), reps: 1, score: 50),
            set(try date("2026-03-03 10:00:00"), score: 70),
            set(try date("2026-02-24 10:00:00"), score: 60),
        ]
        let summary = ProgressSummary(sets: sets, now: try date("2026-03-18 12:00:00"), calendar: calendar)
        #expect(summary.weeks.suffix(4).map(\.score) == [60, 70, nil, 95])
        #expect(summary.scorePoints.map(\.score) == [60, 70, 95])
        let segments = summary.scorePoints.map(\.segment)
        #expect(segments[0] == segments[1])
        #expect(segments[1] != segments[2])
        #expect(summary.latestScore == 95)
    }

    @Test func topIssuesSkipHintsAndOldWeeks() throws {
        let sets = [
            set(try date("2026-03-17 10:00:00"), reps: 2, issues: ["kneesCaveIn", "bodyNotVisible"]),
            set(try date("2026-03-10 10:00:00"), reps: 3, issues: ["insufficientDepth", "fromTheFuture"]),
            set(try date("2025-03-10 10:00:00"), reps: 50, issues: ["hipsSagging"]),
        ]
        let summary = ProgressSummary(sets: sets, now: try date("2026-03-18 12:00:00"), calendar: calendar)
        #expect(summary.topIssues == [
            .init(title: IssueTitle.unknown, reps: 3),
            .init(title: FormIssue.insufficientDepth.title, reps: 3),
            .init(title: FormIssue.kneesCaveIn.title, reps: 2),
        ])
    }
}
