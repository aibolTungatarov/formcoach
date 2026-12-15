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
        let history = FakeHistory([
            .make(day: 0, reps: 5, score: 60),
            .make(day: 3, .pushUp, reps: 12, score: 91, issues: ["Таз провисает", "Таз провисает"]),
        ])
        let text = try await WorkoutHistoryReport.chatContext(from: history)
        #expect(text.contains("4 декабря: отжимания, 12 повторений, техника 91 из 100, ошибки: Таз провисает ×2"))
        #expect(text.contains("1 декабря: приседания, 5 повторений, техника 60 из 100, ошибки: нет"))
        let newer = try #require(text.range(of: "4 декабря")), older = try #require(text.range(of: "1 декабря"))
        #expect(newer.lowerBound < older.lowerBound)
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
