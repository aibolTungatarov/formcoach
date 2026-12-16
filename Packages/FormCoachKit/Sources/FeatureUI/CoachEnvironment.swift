import SwiftUI
import CoachAI

extension EnvironmentValues {
    /// Finished sets for the coach. Empty until the app injects its storage.
    @Entry public var workoutHistory: any WorkoutHistoryProviding = EmptyWorkoutHistory()
}

/// Says discreetly where a coach text came from, so built-in tips are never taken for AI output.
/// When the AI was asked but failed, says why.
struct CoachSourceLabel: View {
    let source: SetReview.Source
    var fallbackReason: CoachModelError?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let fallbackReason {
                Label(fallbackReason.message, systemImage: "exclamationmark.icloud")
            }
            Label(title, systemImage: symbol)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var title: String {
        switch source {
        case .cloud: String(localized: "Ответ ИИ")
        case .template: String(localized: "Встроенные подсказки")
        }
    }

    private var symbol: String {
        switch source {
        case .cloud: "sparkles"
        case .template: "text.book.closed"
        }
    }
}
