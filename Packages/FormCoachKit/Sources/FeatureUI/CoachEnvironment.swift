import SwiftUI
import CoachAI

extension EnvironmentValues {
    /// Finished sets for the coach. Empty until the app injects its storage.
    @Entry public var workoutHistory: any WorkoutHistoryProviding = EmptyWorkoutHistory()
}

/// Says discreetly where a coach text came from, so built-in tips are never taken for AI output.
struct CoachSourceLabel: View {
    let source: SetReview.Source

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private var title: String {
        switch source {
        case .foundationModels: "ИИ на устройстве"
        case .template: "Встроенные подсказки"
        }
    }

    private var symbol: String {
        switch source {
        case .foundationModels: "sparkles"
        case .template: "text.book.closed"
        }
    }
}
