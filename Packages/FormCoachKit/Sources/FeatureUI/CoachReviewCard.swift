import SwiftUI
import CoachAI
import FormEngine

/// The coach's review of one set: loading, streaming and done states.
/// The review is generated once per `input`, not on every redraw or reappearance.
public struct CoachReviewCard: View {
    private let input: SetSummaryInput
    private let service: any CoachService
    private let onReview: (SetReview) -> Void

    @State private var update: SetReviewUpdate?
    /// The input `update` was made for.
    @State private var reviewedInput: SetSummaryInput?

    /// - Parameter onReview: called once with the complete review, e.g. to save it.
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

            if let update {
                content(update.review)
                if update.isFinal {
                    CoachSourceLabel(source: update.review.source)
                } else {
                    progress("Тренер пишет…")
                }
            } else {
                progress("Разбираю подход…")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .task(id: input) { await load() }
    }

    private var isAI: Bool { update?.review.source == .foundationModels }
    private var title: String { isAI ? "Разбор от ИИ-тренера" : "Разбор подхода" }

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

    private func progress(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        if reviewedInput == input, update?.isFinal == true { return }
        update = nil
        reviewedInput = input
        do {
            for try await next in service.reviewStream(set: input) {
                update = next
                if next.isFinal { onReview(next.review) }
            }
        } catch {
            // Coaches fall back on their own; this only covers a custom service that does not.
            guard !Task.isCancelled else { return }
            let review = TemplateCoachService().makeReview(input)
            update = SetReviewUpdate(review: review, isFinal: true)
            onReview(review)
        }
    }
}

#Preview {
    CoachReviewCard(
        input: SetSummaryInput(exercise: .squat, reps: 8, issues: ["Колени заваливаются внутрь"], score: 82),
        service: TemplateCoachService()
    )
    .padding()
}
