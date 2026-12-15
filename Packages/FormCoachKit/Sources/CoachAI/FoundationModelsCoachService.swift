import Foundation
import FormEngine

/// Set review written by the on-device model.
/// Falls back to `fallback` if the model is unavailable or generation fails.
public struct FoundationModelsCoachService: CoachService {
    static let maxTips = 3

    private let fallback: TemplateCoachService
    private let model: any CoachLanguageModel

    public init(
        fallback: TemplateCoachService = TemplateCoachService(),
        model: any CoachLanguageModel = CoachModelFactory.make()
    ) {
        self.fallback = fallback
        self.model = model
    }

    /// `true` when the system model is ready and supports Russian.
    public static var isAvailable: Bool { CoachModelFactory.make().status == .ready }

    static let instructions = """
        Ты — доброжелательный персональный тренер в приложении FormCoach. \
        Приложение проверяет технику упражнений по камере и передаёт тебе итог подхода. \
        Отвечай только на русском языке, на «ты», кратко и конкретно. \
        Не придумывай ошибок, которых нет во входных данных. \
        \(CoachSafety.modelRule)
        """

    public func review(set: SetSummaryInput) async throws -> SetReview {
        try await review(set: set) { _ in }
    }

    public func reviewStream(set: SetSummaryInput) -> AsyncThrowingStream<SetReviewUpdate, any Error> {
        cancellableStream { yield in
            let review = try await review(set: set) { yield(SetReviewUpdate(review: $0, isFinal: false)) }
            yield(SetReviewUpdate(review: review, isFinal: true))
        }
    }

    private func review(
        set: SetSummaryInput,
        onPartial: @escaping @Sendable (SetReview) -> Void
    ) async throws -> SetReview {
        try Task.checkCancellation()
        // With no counted reps there is nothing to analyze, and a model would only make something up.
        guard set.reps > 0, model.status == .ready else { return fallback.makeReview(set) }
        do {
            let draft = try await model.generateReview(
                instructions: Self.instructions,
                prompt: Self.prompt(for: set),
                onPartial: { draft in
                    if let partial = Self.review(from: draft) { onPartial(partial) }
                }
            )
            try Task.checkCancellation()
            return Self.review(from: draft) ?? fallback.makeReview(set)
        } catch {
            try rethrowIfCancelled(error)
            // Guardrail violation, context overflow, unsupported language, etc.
            return fallback.makeReview(set)
        }
    }

    /// `nil` while the draft has no summary yet.
    static func review(from draft: SetReviewDraft) -> SetReview? {
        let summary = draft.summary.trimmed
        guard !summary.isEmpty else { return nil }
        return SetReview(
            summary: summary,
            tips: Array(draft.tips.map(\.trimmed).filter { !$0.isEmpty }.prefix(maxTips)),
            encouragement: draft.encouragement.trimmed,
            source: .foundationModels
        )
    }

    static func prompt(for set: SetSummaryInput) -> String {
        let issues = TemplateCoachService.rankIssues(set.issues)
        let issuesText = issues.isEmpty
            ? "ошибок не обнаружено"
            : issues.map { "- \($0.text) (повторений с ошибкой: \($0.count))" }.joined(separator: "\n")
        return """
            Упражнение: \(set.exercise.coachName).
            Повторений: \(set.reps).
            Оценка техники: \(set.score) из 100.
            Ошибки техники:
            \(issuesText)

            Дай разбор этого подхода.
            """
    }
}
