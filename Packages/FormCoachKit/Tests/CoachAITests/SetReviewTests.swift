import FormEngine
import Testing
@testable import CoachAI

private let input = SetSummaryInput(
    exercise: .squat,
    reps: 8,
    issues: ["колени заваливаются внутрь", "недостаточная глубина", "колени заваливаются внутрь"],
    score: 76
)
private let draft = SetReviewDraft(summary: "Хорошо.", tips: ["Колени шире."], encouragement: "Вперёд!")

@Suite struct SetReviewTests {
    @Test func factoryPicksTheModelOnlyWhenConfigured() {
        #expect(CoachServiceFactory.make(model: FakeModel(status: .ready)) is CloudCoachService)
        #expect(CoachServiceFactory.make(model: FakeModel(status: .notConfigured)) is TemplateCoachService)
    }

    @Test func cleansUpModelOutput() async throws {
        let model = FakeModel(review: {
            SetReviewDraft(summary: " Итог \n", tips: ["", " 1 ", "2", "3", "4"], encouragement: " Да ")
        })
        let review = try await CloudCoachService(model: model).review(set: input)
        #expect(review == SetReview(summary: "Итог", tips: ["1", "2", "3"], encouragement: "Да", source: .cloud))
        #expect(model.log.reviews == [input])
    }

    @Test(arguments: CoachModelError.allCases)
    func everyFailureEndsInTheTemplateAndSaysWhy(error: CoachModelError) async throws {
        let review = try await CloudCoachService(model: FakeModel(review: { throw error })).review(set: input)
        var expected = TemplateCoachService().makeReview(input)
        expected.fallbackReason = error
        #expect(review == expected)
        #expect(review.source == .template)
        #expect(!error.message.isEmpty)
    }

    @Test func modelIsNotCalledUnlessConfigured() async throws {
        let model = FakeModel(status: .notConfigured, review: { draft })
        let review = try await CloudCoachService(model: model).review(set: input)
        #expect(review == TemplateCoachService().makeReview(input))
        #expect(model.log.isEmpty)
    }

    @Test func emptyModelOutputFallsBack() async throws {
        let model = FakeModel(review: { SetReviewDraft(summary: "  ", tips: ["Совет"]) })
        let review = try await CloudCoachService(model: model).review(set: input)
        #expect(review.source == .template)
        #expect(review.fallbackReason == .unavailable)
    }

    @Test func setWithoutRepsIsNotSentToTheModel() async throws {
        let model = FakeModel(review: { draft })
        let empty = SetSummaryInput(exercise: .squat, reps: 0, issues: [], score: 0)
        let review = try await CloudCoachService(model: model).review(set: empty)
        #expect(review.source == .template)
        #expect(review.fallbackReason == nil)
        #expect(review.summary.contains("ни одного повторения"))
        #expect(model.log.isEmpty)
    }

    @Test func cancellationIsNotTurnedIntoAFallback() async {
        let started = Gate()
        let model = FakeModel(review: {
            started.open()
            // A model may report cancellation as some other error.
            do { try await waitForCancellation() } catch { throw CoachModelError.unavailable }
            return draft
        })
        let task = Task { try await CloudCoachService(model: model).review(set: input) }
        await started.wait()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func templateTipsExplainHowToFixTheIssue() {
        let review = TemplateCoachService().makeReview(input)
        #expect(review.tips.count == 2)
        #expect(review.tips[0].hasPrefix("Колени заваливаются внутрь (в 2 повторениях). "))
        #expect(review.tips[0].contains("раздвигаешь пол"))
        #expect(review.tips[1].contains("параллельны полу"))
    }

    @Test func adviceDependsOnTheExerciseAndDirection() {
        #expect(TechniqueAdvice.tip(for: "Недостаточная глубина", exercise: .pushUp).contains("локтях"))
        #expect(TechniqueAdvice.tip(for: "Таз провисает", exercise: .pushUp).contains("пресс"))
        #expect(TechniqueAdvice.tip(for: "Таз слишком высоко", exercise: .pushUp).contains("Опусти таз"))
        #expect(TechniqueAdvice.tip(for: "Корпус наклоняется вперёд", exercise: .lunge).contains("грудь выше"))
        #expect(!TechniqueAdvice.tip(for: "Что-то новое", exercise: .squat).isEmpty)
    }
}
