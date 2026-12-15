import Foundation

/// An answer in the coach chat, possibly still growing.
public struct CoachAnswer: Sendable, Equatable {
    /// Everything received so far.
    public var text: String
    public var source: SetReview.Source
    /// Questions worth offering next.
    public var suggestions: [String]
    /// The question is about planning, so the UI may offer the weekly plan.
    public var offersPlan: Bool
    public var isFinal: Bool

    public init(
        text: String,
        source: SetReview.Source,
        suggestions: [String] = [],
        offersPlan: Bool = false,
        isFinal: Bool
    ) {
        self.text = text
        self.source = source
        self.suggestions = suggestions
        self.offersPlan = offersPlan
        self.isFinal = isFinal
    }

    /// Questions both the model and the built-in coach can answer.
    public static let starterQuestions = [
        "Почему колени уходят внутрь?",
        "Как держать корпус в отжиманиях?",
        "Сколько подходов делать?",
        "Какой у меня прогресс?",
    ]
}

/// The coach chat: on-device model when it is ready, built-in answers otherwise.
public actor CoachConversation {
    /// Rough budget for the 4096-token context window, leaving room for instructions, tool output
    /// and the next answer (Russian text takes about one token per two or three characters).
    static let maxSessionCharacters = 5_000
    static let condensedTurnCount = 2
    static let condensedTurnCharacters = 400
    static let maxQuestionCharacters = 1_000

    private let model: any CoachLanguageModel
    private let history: any WorkoutHistoryProviding
    private let responder = TemplateChatResponder()

    /// A session is taken out of `idleSession` for the duration of a request and returned only after
    /// success. So it never gets two requests at once, and a cancelled or failed one is never reused.
    private struct Session {
        var chat: any CoachChatSession
        var profile: CoachProfile
        var characters: Int
    }

    private var idleSession: Session?
    /// The latest turns, as many as a condensed session needs.
    private var turns: [CoachChatTurn] = []

    public init(
        model: any CoachLanguageModel = CoachModelFactory.make(),
        history: any WorkoutHistoryProviding
    ) {
        self.model = model
        self.history = history
    }

    /// Whether answers currently come from the model.
    public nonisolated var modelStatus: CoachModelStatus { model.status }

    /// Streams the answer; the last update has `isFinal == true`. If the consuming task is cancelled,
    /// the stream ends without a final update and generation stops.
    public nonisolated func streamAnswer(
        to question: String,
        profile: CoachProfile
    ) -> AsyncThrowingStream<CoachAnswer, any Error> {
        cancellableStream { yield in
            let answer = try await self.answer(to: question, profile: profile) { yield($0) }
            yield(answer)
        }
    }

    /// Returns the final answer. Throws only `CancellationError`.
    public func answer(
        to question: String,
        profile: CoachProfile,
        onPartial: @escaping @Sendable (CoachAnswer) -> Void = { _ in }
    ) async throws -> CoachAnswer {
        try Task.checkCancellation()
        let question = question.trimmed.truncated(to: Self.maxQuestionCharacters)
        let topic = CoachTopic(question: question)

        // Safety advice must not depend on what a model decides to say.
        if topic == .pain {
            let answer = try await responder.answer(to: question, profile: profile, history: history)
            remember(question, answer.text)
            idleSession = nil // The next session is built from `turns`, so the model knows about the pain.
            return answer
        }

        if model.status == .ready {
            do {
                let text = try await modelAnswer(to: question, profile: profile) { partial in
                    onPartial(CoachAnswer(text: partial, source: .foundationModels, isFinal: false))
                }
                return CoachAnswer(
                    text: text,
                    source: .foundationModels,
                    offersPlan: topic.offersPlan,
                    isFinal: true
                )
            } catch {
                try rethrowIfCancelled(error)
            }
        }
        return try await responder.answer(to: question, profile: profile, history: history)
    }

    private func modelAnswer(
        to question: String,
        profile: CoachProfile,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        var session = takeSession(for: question, profile: profile)
        var text: String
        do {
            text = try await session.chat.answer(to: question, onPartial: onPartial)
        } catch CoachModelError.contextOverflow {
            try Task.checkCancellation()
            // Tool output can overflow even a short chat, so the retry starts with no turns at all.
            session = makeSession(profile: profile, turns: [])
            text = try await session.chat.answer(to: question, onPartial: onPartial)
        }
        try Task.checkCancellation()
        text = text.trimmed
        guard !text.isEmpty else { throw CoachModelError.failed("empty answer") }

        remember(question, text)
        session.characters += question.count + text.count
        idleSession = session
        return text
    }

    /// The current session, or a condensed one if it is missing, nearly full, or for another profile.
    private func takeSession(for question: String, profile: CoachProfile) -> Session {
        defer { idleSession = nil }
        if let session = idleSession, session.profile == profile,
           session.characters + question.count <= Self.maxSessionCharacters {
            return session
        }
        return makeSession(profile: profile, turns: turns)
    }

    private func remember(_ question: String, _ answer: String) {
        turns.append(CoachChatTurn(
            question: question.truncated(to: Self.condensedTurnCharacters),
            answer: answer.truncated(to: Self.condensedTurnCharacters)
        ))
        turns = turns.suffix(Self.condensedTurnCount)
    }

    private func makeSession(profile: CoachProfile, turns: [CoachChatTurn]) -> Session {
        Session(
            chat: model.makeChatSession(
                instructions: Self.instructions(for: profile),
                turns: turns,
                history: history
            ),
            profile: profile,
            characters: turns.reduce(0) { $0 + $1.question.count + $1.answer.count }
        )
    }

    static func instructions(for profile: CoachProfile) -> String {
        """
        Ты — доброжелательный персональный тренер в приложении FormCoach. Приложение проверяет по камере \
        технику приседаний, отжиманий и выпадов. \(profile.promptText) \
        Отвечай только на русском языке, на «ты», в двух-пяти предложениях, без разметки. \
        На вопросы о прогрессе, прошлых подходах и ошибках отвечай только по данным инструмента \
        getWorkoutHistory. Не придумывай цифры; если данных нет, так и скажи. \
        Если вопрос не о тренировках, вежливо скажи, что не можешь помочь. \
        \(CoachSafety.modelRule)
        """
    }
}
