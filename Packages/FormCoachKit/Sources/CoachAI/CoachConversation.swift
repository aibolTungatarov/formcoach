import Foundation
import FormEngine

/// An answer in the coach chat, possibly still growing.
public struct CoachAnswer: Sendable, Equatable {
    /// Everything received so far.
    public var text: String
    public var source: SetReview.Source
    /// Set when the model was asked but failed, so this is a built-in answer.
    public var fallbackReason: CoachModelError?
    /// Questions worth offering next.
    public var suggestions: [String]
    /// The question is about planning, so the UI may offer the weekly plan.
    public var offersPlan: Bool
    public var isFinal: Bool

    public init(
        text: String,
        source: SetReview.Source,
        fallbackReason: CoachModelError? = nil,
        suggestions: [String] = [],
        offersPlan: Bool = false,
        isFinal: Bool
    ) {
        self.text = text
        self.source = source
        self.fallbackReason = fallbackReason
        self.suggestions = suggestions
        self.offersPlan = offersPlan
        self.isFinal = isFinal
    }

    /// Questions both the model and the built-in coach can answer.
    public static var starterQuestions: [String] { [
        localized(ru: "Почему колени уходят внутрь?", en: "Why do my knees cave in?"),
        localized(ru: "Как держать корпус в отжиманиях?", en: "How do I keep my body straight in push-ups?"),
        localized(ru: "Сколько подходов делать?", en: "How many sets should I do?"),
        localized(ru: "Какой у меня прогресс?", en: "How is my progress?"),
    ] }
}

/// The coach chat: the cloud model when it is configured and reachable, built-in answers otherwise.
/// The server keeps nothing between requests, so every request carries the recent turns.
public actor CoachConversation {
    // Together these stay well within the server's request limits.
    static let maxTurns = 6
    static let maxQuestionCharacters = 1_000
    static let maxAnswerCharacters = 2_000

    private let model: any CoachLanguageModel
    private let history: any WorkoutHistoryProviding
    private let responder = TemplateChatResponder()
    /// Oldest first.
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
            remember(question, answer.text) // The model should know about the pain later on.
            return answer
        }

        var fallbackReason: CoachModelError?
        if model.status == .ready, !question.isEmpty {
            do {
                let text = try await modelAnswer(to: question, profile: profile) { partial in
                    onPartial(CoachAnswer(text: partial, source: .cloud, isFinal: false))
                }
                return CoachAnswer(text: text, source: .cloud, offersPlan: topic.offersPlan, isFinal: true)
            } catch {
                try rethrowIfCancelled(error)
                fallbackReason = CoachModelError(anyError: error)
            }
        }
        var answer = try await responder.answer(to: question, profile: profile, history: history)
        answer.fallbackReason = fallbackReason
        return answer
    }

    private func modelAnswer(
        to question: String,
        profile: CoachProfile,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let request = CoachChatRequest(
            question: question,
            turns: turns,
            profile: profile,
            history: try await WorkoutHistoryReport.chatContext(from: history)
        )
        let text = try await model.answer(to: request, onPartial: onPartial).trimmed
        try Task.checkCancellation()
        guard !text.isEmpty else { throw CoachModelError.unavailable }
        remember(question, text)
        return text
    }

    private func remember(_ question: String, _ answer: String) {
        turns.append(CoachChatTurn(question: question, answer: answer.truncated(to: Self.maxAnswerCharacters)))
        turns = turns.suffix(Self.maxTurns)
    }
}
