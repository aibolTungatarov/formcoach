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
    private func collect(_ service: any CoachService, _ input: SetSummaryInput = input) async throws -> [SetReviewUpdate] {
        var updates: [SetReviewUpdate] = []
        for try await update in service.reviewStream(set: input) { updates.append(update) }
        return updates
    }

    @Test func promptContainsTheFactsAndRanksIssues() throws {
        let prompt = FoundationModelsCoachService.prompt(for: input)
        #expect(prompt.contains("приседания"))
        #expect(prompt.contains("Повторений: 8"))
        #expect(prompt.contains("76 из 100"))
        let knees = try #require(prompt.range(of: "колени заваливаются внутрь (повторений с ошибкой: 2)"))
        let depth = try #require(prompt.range(of: "недостаточная глубина (повторений с ошибкой: 1)"))
        #expect(knees.lowerBound < depth.lowerBound)
    }

    @Test func promptSaysWhenThereAreNoIssues() {
        let prompt = FoundationModelsCoachService.prompt(for: .init(exercise: .lunge, reps: 5, issues: [" "], score: 95))
        #expect(prompt.contains("ошибок не обнаружено"))
    }

    @Test func instructionsForbidMedicalAdvice() {
        for text in [
            FoundationModelsCoachService.instructions,
            CoachPlanService.instructions,
            CoachConversation.instructions(for: CoachProfile()),
        ] {
            #expect(text.contains("медицинских советов"))
            #expect(text.contains("врачу"))
        }
    }

    @Test func factoryPicksTheModelOnlyWhenReady() {
        #expect(CoachServiceFactory.make(model: FakeModel(status: .ready)) is FoundationModelsCoachService)
        #expect(CoachServiceFactory.make(model: FakeModel(status: .unavailable)) is TemplateCoachService)
        #expect(CoachServiceFactory.make(model: FakeModel(status: .unsupportedLanguage)) is TemplateCoachService)
    }

    @Test func streamsPartialTextThenTheFinalReview() async throws {
        let model = FakeModel(review: { onPartial in
            onPartial(SetReviewDraft()) // Nothing to show yet, must be skipped.
            onPartial(SetReviewDraft(summary: "Хор"))
            onPartial(SetReviewDraft(summary: "Хорошо.", tips: ["Колени"]))
            return draft
        })
        let updates = try await collect(FoundationModelsCoachService(model: model))
        #expect(updates.map(\.review.summary) == ["Хор", "Хорошо.", "Хорошо."])
        #expect(updates.map(\.isFinal) == [false, false, true])
        #expect(updates.allSatisfy { $0.review.source == .foundationModels })
        #expect(updates.last?.review.tips == ["Колени шире."])
    }

    @Test func cleansUpModelOutput() async throws {
        let model = FakeModel(review: { _ in
            SetReviewDraft(summary: " Итог \n", tips: ["", " 1 ", "2", "3", "4"], encouragement: " Да ")
        })
        let review = try await FoundationModelsCoachService(model: model).review(set: input)
        #expect(review == SetReview(summary: "Итог", tips: ["1", "2", "3"], encouragement: "Да", source: .foundationModels))
    }

    @Test(arguments: [
        CoachModelError.unavailable, .unsupportedLanguage, .refused, .contextOverflow, .failed("x"),
    ])
    func everyFailureEndsInTheTemplate(error: CoachModelError) async throws {
        let model = FakeModel(review: { onPartial in
            onPartial(SetReviewDraft(summary: "Хор"))
            throw error
        })
        let updates = try await collect(FoundationModelsCoachService(model: model))
        let last = try #require(updates.last)
        #expect(last.isFinal)
        #expect(last.review == TemplateCoachService().makeReview(input))
        #expect(last.review.source == .template)
    }

    @Test(arguments: [CoachModelStatus.unavailable, .unsupportedLanguage])
    func modelIsNotCalledUnlessReady(status: CoachModelStatus) async throws {
        let model = FakeModel(status: status, review: { _ in draft })
        let review = try await FoundationModelsCoachService(model: model).review(set: input)
        #expect(review.source == .template)
        #expect(model.log.prompts.isEmpty)
    }

    @Test func emptyModelOutputFallsBack() async throws {
        let model = FakeModel(review: { _ in SetReviewDraft(summary: "  ", tips: ["Совет"]) })
        #expect(try await FoundationModelsCoachService(model: model).review(set: input).source == .template)
    }

    @Test func setWithoutRepsIsNotSentToTheModel() async throws {
        let model = FakeModel(review: { _ in draft })
        let empty = SetSummaryInput(exercise: .squat, reps: 0, issues: [], score: 0)
        let review = try await FoundationModelsCoachService(model: model).review(set: empty)
        #expect(review.source == .template)
        #expect(review.summary.contains("ни одного повторения"))
        #expect(model.log.prompts.isEmpty)
    }

    @Test func cancellationIsNotTurnedIntoAFallback() async {
        let started = Gate()
        let model = FakeModel(review: { _ in
            started.open()
            // The framework may report cancellation as some other error.
            do { try await waitForCancellation() } catch { throw CoachModelError.failed("cancelled") }
            return draft
        })
        let task = Task { try await FoundationModelsCoachService(model: model).review(set: input) }
        await started.wait()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func cancellingTheStreamConsumerStopsTheModel() async throws {
        let started = Gate(), stopped = Gate()
        let model = FakeModel(review: { onPartial in
            onPartial(SetReviewDraft(summary: "Хор"))
            started.open()
            defer { stopped.open() }
            try await waitForCancellation()
            return draft
        })
        let task = Task { try await collect(FoundationModelsCoachService(model: model)) }
        await started.wait()
        task.cancel()
        await stopped.wait()
        let updates = (try? await task.value) ?? []
        #expect(!updates.map(\.isFinal).contains(true))
    }

    @Test func templateStreamsOneFinalUpdate() async throws {
        let updates = try await collect(TemplateCoachService())
        #expect(updates == [SetReviewUpdate(review: TemplateCoachService().makeReview(input), isFinal: true)])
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
