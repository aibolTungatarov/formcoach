/// Set review written by the cloud model, or by `fallback` when the model can't help.
public struct CloudCoachService: CoachService {
    static let maxTips = 3

    private let model: any CoachLanguageModel
    private let fallback: TemplateCoachService

    public init(model: any CoachLanguageModel, fallback: TemplateCoachService = TemplateCoachService()) {
        self.model = model
        self.fallback = fallback
    }

    public func review(set: SetSummaryInput) async throws -> SetReview {
        try Task.checkCancellation()
        // With no counted reps there is nothing to analyze, and a model would only make something up.
        guard set.reps > 0, model.status == .ready else { return fallback.makeReview(set) }
        do {
            let draft = try await model.generateReview(of: set)
            try Task.checkCancellation()
            guard let review = Self.review(from: draft) else { throw CoachModelError.unavailable }
            return review
        } catch {
            try rethrowIfCancelled(error)
            var review = fallback.makeReview(set)
            review.fallbackReason = CoachModelError(anyError: error)
            return review
        }
    }

    /// `nil` if the draft has no summary.
    static func review(from draft: SetReviewDraft) -> SetReview? {
        let summary = draft.summary.trimmed
        guard !summary.isEmpty else { return nil }
        return SetReview(
            summary: summary,
            tips: Array(draft.tips.map(\.trimmed).filter { !$0.isEmpty }.prefix(maxTips)),
            encouragement: draft.encouragement.trimmed,
            source: .cloud
        )
    }
}
