import SwiftUI
import CoachAI
import FormEngine

/// The coach's review of one set: loading and done states.
/// The review is generated once per `input`, not on every redraw or reappearance.
public struct CoachReviewCard: View {
    private let input: SetSummaryInput
    private let service: any CoachService
    private let onReview: (SetReview) -> Void

    @State private var review: SetReview?
    /// The input `review` was made for.
    @State private var reviewedInput: SetSummaryInput?

    /// - Parameter onReview: called with each complete review, e.g. to save it.
    public init(
        input: SetSummaryInput,
        service: any CoachService = CoachServiceFactory.make(),
        onReview: @escaping (SetReview) -> Void = { _ in }
    ) {
        self.input = input
        self.service = service
        self.onReview = onReview
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: isAI ? "sparkles" : "text.bubble")
                .font(.headline)
                .foregroundStyle(.tint)
                .accessibilityAddTraits(.isHeader)

            if let review {
                content(review)
                CoachSourceLabel(source: review.source, fallbackReason: review.fallbackReason)
                if review.fallbackReason != nil {
                    Button("Спросить ИИ ещё раз", systemImage: "arrow.clockwise") { self.review = nil }
                        .buttonStyle(.bordered)
                }
            } else {
                progress
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .task(id: Request(input: input, isReviewed: review != nil)) { await load() }
    }

    /// Loads again when the set changes or the user clears the review to retry.
    private struct Request: Equatable {
        var input: SetSummaryInput
        var isReviewed: Bool
    }

    private var isAI: Bool { review?.source == .cloud }
    private var title: String { isAI ? String(localized: "Разбор от ИИ-тренера") : String(localized: "Разбор подхода") }

    private func content(_ review: SetReview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(review.summary)
            ForEach(Array(review.tips.enumerated()), id: \.offset) { _, tip in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "arrow.right.circle.fill")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text(tip)
                }
                .accessibilityElement(children: .combine)
            }
            .font(.subheadline)
            if !review.encouragement.isEmpty {
                Text(review.encouragement)
                    .font(.subheadline.weight(.semibold))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var progress: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("Разбираю подход…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        if reviewedInput == input, review != nil { return }
        review = nil
        reviewedInput = input
        let made: SetReview
        do {
            made = try await service.review(set: input)
        } catch {
            // Coaches fall back on their own; this only covers a custom service that does not.
            made = TemplateCoachService().makeReview(input)
        }
        guard !Task.isCancelled else { return }
        review = made
        onReview(made)
    }
}

#Preview {
    CoachReviewCard(
        input: SetSummaryInput(exercise: .squat, reps: 8, issues: ["Колени заваливаются внутрь"], score: 82),
        service: TemplateCoachService()
    )
    .padding()
}
