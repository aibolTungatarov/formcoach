import Foundation
import FormEngine
import Testing
@testable import CoachAI

@Suite struct WorkoutHistoryTests {
    @Test func emptyHistory() async throws {
        #expect(try await EmptyWorkoutHistory().recentSets(limit: 5).isEmpty)
        #expect(try await WorkoutHistoryReport.chatContext(from: EmptyWorkoutHistory()) == WorkoutHistoryReport.emptyText)
    }

    @Test func chatGetsALimitedNumberOfSets() async throws {
        let history = FakeHistory((0..<40).map { .make(day: $0) })
        let text = try await WorkoutHistoryReport.chatContext(from: history)
        #expect(history.requestedLimits == [WorkoutHistoryReport.chatSetLimit])
        #expect(text.components(separatedBy: "ошибки:").count - 1 == WorkoutHistoryReport.chatSetLimit)
    }

    @Test func chatContextStaysCompact() async throws {
        let issues = (0..<20).map { "Очень длинное описание ошибки техники номер \($0)" }
        let text = try await WorkoutHistoryReport.chatContext(
            from: FakeHistory((0..<20).map { .make(day: $0, issues: issues) })
        )
        #expect(text.count <= WorkoutHistoryReport.maxChatCharacters)
        #expect(text.hasPrefix("Приседания: 20 подходов"))
    }

    @Test func chatListsNewestFirstWithAllFacts() async throws {
        let older = WorkoutHistoryEntry.make(day: 0, reps: 5, score: 60)
        let newer = WorkoutHistoryEntry.make(
            day: 3, .pushUp, reps: 12, score: 91, issues: ["Таз провисает", "Таз провисает"]
        )
        let history = FakeHistory([older, newer])
        let text = try await WorkoutHistoryReport.chatContext(from: history)
        let newerTime = WorkoutHistoryReport.dateTimeText(newer.date), olderTime = WorkoutHistoryReport.dateTimeText(older.date)
        #expect(text.hasSuffix("""
        Подходы, сначала новые:
        Последний подход, \(newerTime): отжимания, 12 повторений, техника 91 из 100, ошибки: Таз провисает ×2
        \(olderTime): приседания, 5 повторений, техника 60 из 100, ошибки: нет
        """))
        #expect(newerTime.hasPrefix("4 декабря, "))
        #expect(olderTime.hasPrefix("1 декабря, "))
    }

    @Test func setsOfOneDayDifferInTime() throws {
        let noon = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 12)))
        #expect(WorkoutHistoryReport.dateTimeText(noon) == "16 декабря, 12:00")
        #expect(WorkoutHistoryReport.dateTimeText(noon.addingTimeInterval(300)) == "16 декабря, 12:05")
    }

    @Test func latestFiltersByExercise() async throws {
        let history = FakeHistory([.make(day: 0, .lunge), .make(day: 1), .make(day: 2)])
        #expect(try await history.latest(1, exercise: .lunge).map(\.exercise) == [.lunge])
        // Looks further back than the limit, so newer sets of other exercises don't hide it.
        #expect(try #require(history.requestedLimits.first) > 1)
    }

    @Test func storageFailureIsReportedAsText() async throws {
        let text = try await WorkoutHistoryReport.chatContext(from: FakeHistory(failure: FakeError()))
        #expect(text == WorkoutHistoryReport.unavailableText)
    }

    @Test func cancelledReadIsNotText() async {
        await #expect(throws: CancellationError.self) {
            try await WorkoutHistoryReport.chatContext(from: FakeHistory(failure: CancellationError()))
        }
    }

    @Test func statsAndTrend() throws {
        let issue = "Недостаточная глубина"
        let report = WorkoutHistoryReport(entries: [
            .make(day: 0, score: 60, issues: [issue, issue]),
            .make(day: 1, score: 70, issues: [issue]),
            .make(day: 2, score: 80),
            .make(day: 3, score: 90),
            .make(day: 4, .lunge, score: 50),
        ])
        let squat = try #require(report.stats(for: .squat))
        #expect(squat.sets == 4)
        #expect(squat.reps == 40)
        #expect(squat.averageScore == 75)
        #expect(squat.trend == 20)
        #expect(squat.topIssue == issue)
        #expect(squat.topIssueCount == 3)
        #expect(report.stats(for: .lunge)?.trend == nil)
        #expect(report.stats(for: .pushUp) == nil)
        #expect(report.summaryText.contains("лучше прежних на 20 баллов"))
    }
}
