import FormEngine
import Testing
@testable import CoachAI

@Suite struct CoachConversationTests {
    private let profile = CoachProfile()

    private func builtIn(_ history: any WorkoutHistoryProviding = EmptyWorkoutHistory()) -> CoachConversation {
        CoachConversation(model: UnavailableCoachModel(), history: history)
    }

    // MARK: - Built-in answers

    @Test func progressComesFromRealHistory() async throws {
        let chat = builtIn(FakeHistory([
            .make(day: 0, reps: 8, score: 70, issues: ["Недостаточная глубина"]),
            .make(day: 5, reps: 13, score: 90),
            .make(day: 2, .lunge, reps: 6, score: 50),
        ]))
        let all = try await chat.answer(to: "Какой у меня прогресс?", profile: profile)
        #expect(all.source == .template)
        #expect(all.text.contains("1 декабря — 6 декабря"))
        #expect(all.text.contains("Приседания: 2 подхода, 21 повторение, средняя техника 80 из 100"))
        #expect(all.text.contains("«недостаточная глубина» (1 раз)"))
        #expect(all.text.contains("Выпады"))

        let lunges = try await chat.answer(to: "Прогресс в выпадах", profile: profile)
        #expect(lunges.text.contains("Выпады: 1 подход"))
        #expect(!lunges.text.contains("Приседания"))
    }

    @Test func progressIsHonestWithoutData() async throws {
        let empty = try await builtIn().answer(to: "Мой прогресс", profile: profile)
        #expect(empty.text.contains("пока нет"))
        let broken = try await builtIn(FakeHistory(failure: FakeError())).answer(to: "Мой прогресс", profile: profile)
        #expect(broken.text.contains("Не получилось прочитать"))
    }

    @Test func unknownQuestionIsAdmittedWithSuggestions() async throws {
        let answer = try await builtIn().answer(to: "Какая завтра погода?", profile: profile)
        #expect(answer.text.contains("нет готового ответа"))
        #expect(answer.suggestions == CoachAnswer.starterQuestions)
    }

    @Test func volumeFollowsTheProfileAndOffersThePlan() async throws {
        let beginner = try await builtIn().answer(to: "Сколько подходов делать?", profile: profile)
        let advanced = try await builtIn().answer(
            to: "Сколько подходов делать?", profile: CoachProfile(goal: .fitness, level: .advanced)
        )
        #expect(beginner.offersPlan)
        #expect(beginner.text.contains("2 подхода по 4") == false) // Never below the level's minimum.
        #expect(beginner.text.contains("2 подхода по 5–6 повторений"))
        #expect(advanced.text.contains("4 подхода по 15 повторений"))
    }

    @Test(arguments: [CoachModelStatus.ready, .unavailable, .unsupportedLanguage])
    func painAlwaysGetsTheSafetyAnswer(status: CoachModelStatus) async throws {
        let model = FakeModel(status: status, chat: { _, _, _ in "Приседай дальше" })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        let answer = try await chat.answer(to: "Болит колено, что делать?", profile: profile)
        #expect(answer.text.contains("Прекрати упражнение"))
        #expect(answer.text.contains("врачу"))
        #expect(answer.source == .template)
        #expect(model.log.prompts.isEmpty)
    }

    // MARK: - Model

    @Test func streamsAnswersFromTheModel() async throws {
        let model = FakeModel(chat: { _, _, onPartial in
            onPartial("Ста")
            onPartial("Ставь стопы")
            return "Ставь стопы шире. "
        })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        var answers: [CoachAnswer] = []
        for try await answer in chat.streamAnswer(to: "Как приседать?", profile: profile) { answers.append(answer) }
        #expect(answers.map(\.text) == ["Ста", "Ставь стопы", "Ставь стопы шире."])
        #expect(answers.map(\.isFinal) == [false, false, true])
        #expect(answers.allSatisfy { $0.source == .foundationModels })
        #expect(model.log.instructions.first?.contains("новичок") == true)
    }

    @Test(arguments: [CoachModelError.unavailable, .unsupportedLanguage, .refused, .failed("x")])
    func failuresFallBackToBuiltInAnswers(error: CoachModelError) async throws {
        let model = FakeModel(chat: { request, _, onPartial in
            if request == 0 {
                onPartial("Нач")
                throw error
            }
            return "Ответ"
        })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        let first = try await chat.answer(to: "Почему колени уходят внутрь?", profile: profile)
        #expect(first.source == .template)
        #expect(first.text.contains("Колени"))

        // The failed session is dropped, and the failed question is not carried over.
        let second = try await chat.answer(to: "А глубина?", profile: profile)
        #expect(second.source == .foundationModels)
        #expect(model.log.sessionTurns == [[], []])
    }

    @Test func keepsOneSessionWhileItFits() async throws {
        let model = FakeModel(chat: { _, _, _ in "Ответ" })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        for _ in 0..<3 { _ = try await chat.answer(to: "Вопрос", profile: profile) }
        #expect(model.log.sessionTurns.count == 1)

        // Instructions contain the profile, so a new one needs a new session.
        _ = try await chat.answer(to: "Вопрос", profile: CoachProfile(goal: .strength))
        #expect(model.log.sessionTurns.count == 2)
        #expect(model.log.sessionTurns[1].count == CoachConversation.condensedTurnCount)
    }

    @Test func longChatIsCondensedBeforeItOverflows() async throws {
        let long = String(repeating: "о", count: 2_000)
        let model = FakeModel(chat: { _, _, _ in long })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        for index in 0..<4 { _ = try await chat.answer(to: "Вопрос \(index)", profile: profile) }
        let sessions = model.log.sessionTurns
        #expect(sessions.count == 2)
        #expect(sessions[1].map(\.question) == ["Вопрос 1", "Вопрос 2"])
        #expect(sessions[1].allSatisfy { $0.answer.count <= CoachConversation.condensedTurnCharacters })
    }

    @Test func overflowIsRetriedOnceWithAFreshSession() async throws {
        let model = FakeModel(chat: { request, _, _ in
            if request == 1 { throw CoachModelError.contextOverflow }
            return "Ответ \(request)"
        })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        _ = try await chat.answer(to: "Первый", profile: profile)
        let answer = try await chat.answer(to: "Второй", profile: profile)
        #expect(answer.text == "Ответ 2")
        #expect(model.log.sessionTurns == [[], []])
    }

    @Test func repeatedOverflowFallsBack() async throws {
        let model = FakeModel(chat: { _, _, _ in throw CoachModelError.contextOverflow })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        #expect(try await chat.answer(to: "Как делать выпады?", profile: profile).source == .template)
        #expect(model.log.prompts.count == 2)
    }

    @Test func painIsRememberedByTheNextSession() async throws {
        let model = FakeModel(chat: { _, _, _ in "Ответ" })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        _ = try await chat.answer(to: "Болит колено", profile: profile)
        _ = try await chat.answer(to: "А что тогда делать?", profile: profile)
        #expect(model.log.sessionTurns.last?.first?.question == "Болит колено")
    }

    @Test func longQuestionIsTruncated() async throws {
        let model = FakeModel(chat: { _, _, _ in "Ответ" })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        _ = try await chat.answer(to: String(repeating: "я", count: 9_000), profile: profile)
        #expect(model.log.prompts.first?.count == CoachConversation.maxQuestionCharacters)
    }

    // MARK: - Cancellation and concurrency

    @Test func cancellationPropagatesAndDropsTheSession() async throws {
        let started = Gate()
        let model = FakeModel(chat: { request, _, _ in
            guard request == 0 else { return "Ответ" }
            started.open()
            do { try await waitForCancellation() } catch { throw CoachModelError.failed("cancelled") }
            return ""
        })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        let task = Task { try await chat.answer(to: "Как делать выпады?", profile: CoachProfile()) }
        await started.wait()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }

        #expect(try await chat.answer(to: "Вопрос", profile: profile).text == "Ответ")
        #expect(model.log.sessionTurns == [[], []])
    }

    @Test func cancelledHistoryReadIsNotAnAnswer() async {
        let chat = builtIn(FakeHistory(failure: CancellationError()))
        await #expect(throws: CancellationError.self) {
            try await chat.answer(to: "Мой прогресс", profile: CoachProfile())
        }
    }

    @Test func aSessionNeverGetsTwoRequestsAtOnce() async throws {
        let bothRunning = Gate()
        let model = FakeModel(chat: { request, _, _ in
            if request == 1 { bothRunning.open() }
            if request <= 1 { await bothRunning.wait() }
            return "Ответ"
        })
        let chat = CoachConversation(model: model, history: EmptyWorkoutHistory())
        async let first = chat.answer(to: "Первый", profile: profile)
        async let second = chat.answer(to: "Второй", profile: profile)
        _ = try await (first, second)
        #expect(model.log.sessionTurns.count == 2)
        #expect(model.log.maxActivePerSession == 1)
    }
}
