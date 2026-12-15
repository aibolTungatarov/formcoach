import Foundation
import FormEngine
import Testing
@testable import CoachAI
#if canImport(FoundationModels)
import FoundationModels
#endif

@Suite struct WorkoutHistoryTests {
    @Test func emptyHistory() async throws {
        #expect(try await EmptyWorkoutHistory().recentSets(limit: 5).isEmpty)
        let text = try await WorkoutHistoryReport.toolOutput(from: EmptyWorkoutHistory(), limit: 5, exercise: nil)
        #expect(text == WorkoutHistoryReport.emptyText)
    }

    @Test(arguments: [(-3, 1), (0, 1), (7, 7), (500, 20)])
    func toolClampsTheLimit(requested: Int, expected: Int) async throws {
        let history = FakeHistory((0..<40).map { .make(day: $0) })
        let text = try await WorkoutHistoryReport.toolOutput(from: history, limit: requested, exercise: nil)
        #expect(history.requestedLimits == [expected])
        #expect(text.components(separatedBy: "ошибки:").count - 1 == expected)
    }

    @Test func toolListsNewestFirstWithAllFacts() async throws {
        let history = FakeHistory([
            .make(day: 0, reps: 5, score: 60),
            .make(day: 3, .pushUp, reps: 12, score: 91, issues: ["Таз провисает", "Таз провисает"]),
        ])
        let text = try await WorkoutHistoryReport.toolOutput(from: history, limit: 10, exercise: nil)
        #expect(text.contains("4 декабря: отжимания, 12 повторений, техника 91 из 100, ошибки: Таз провисает ×2"))
        #expect(text.contains("1 декабря: приседания, 5 повторений, техника 60 из 100, ошибки: нет"))
        let newer = try #require(text.range(of: "4 декабря")), older = try #require(text.range(of: "1 декабря"))
        #expect(newer.lowerBound < older.lowerBound)
    }

    @Test func toolFiltersByExercise() async throws {
        let history = FakeHistory([.make(day: 0, .lunge), .make(day: 1), .make(day: 2)])
        let text = try await WorkoutHistoryReport.toolOutput(from: history, limit: 1, exercise: .lunge)
        #expect(text.contains("выпады"))
        #expect(!text.contains("приседания"))
        // Looks further back than the limit, so newer sets of other exercises don't hide it.
        #expect(try #require(history.requestedLimits.first) > 1)
    }

    @Test func storageFailureIsReportedAsText() async throws {
        let text = try await WorkoutHistoryReport.toolOutput(from: FakeHistory(failure: FakeError()), limit: 5, exercise: nil)
        #expect(text == WorkoutHistoryReport.unavailableText)
    }

    @Test func cancellationLeavesTheTool() async {
        await #expect(throws: CancellationError.self) {
            try await WorkoutHistoryReport.toolOutput(
                from: FakeHistory(failure: CancellationError()), limit: 5, exercise: nil
            )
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

    #if canImport(FoundationModels)
    @Test func modelToolReadsTheProvider() async throws {
        let tool = WorkoutHistoryTool(history: FakeHistory([.make(.pushUp, reps: 7)]))
        #expect(tool.name == "getWorkoutHistory")
        #expect(CoachConversation.instructions(for: CoachProfile()).contains(tool.name))
        let arguments = try WorkoutHistoryTool.Arguments(
            GeneratedContent(properties: ["limit": 3, "exercise": "pushUp"])
        )
        #expect(try await tool.call(arguments: arguments).contains("отжимания, 7 повторений"))
    }

    @Test func frameworkErrorsAreTranslated() {
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "test")
        #expect(CoachModelError(LanguageModelSession.GenerationError.exceededContextWindowSize(context)) == .contextOverflow)
        #expect(CoachModelError(LanguageModelSession.GenerationError.guardrailViolation(context)) == .refused)
        #expect(CoachModelError(LanguageModelSession.GenerationError.unsupportedLanguageOrLocale(context)) == .unsupportedLanguage)
        #expect(CoachModelError(LanguageModelSession.GenerationError.assetsUnavailable(context)) == .unavailable)
        guard case .failed = CoachModelError(FakeError()) else {
            Issue.record("Unknown errors must map to .failed")
            return
        }
    }
    #endif
}
