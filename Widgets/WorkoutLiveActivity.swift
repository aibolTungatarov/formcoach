import ActivityKit
import FormEngine
import SwiftUI
import WidgetKit
import WorkoutLink

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .padding()
                .activityBackgroundTint(.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading, priority: 1) {
                    Label(state.exercise.displayName, systemImage: state.exercise.symbolName)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ClockText(state: state)
                        .font(.headline)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .firstTextBaseline) {
                        RepsText(state: state)
                        Spacer()
                        StatusText(state: state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: state.exercise.symbolName).foregroundStyle(.tint)
            } compactTrailing: {
                Text("\(state.reps)").font(.headline).monospacedDigit()
            } minimal: {
                Text("\(state.reps)").font(.headline).monospacedDigit()
            }
        }
    }
}

private struct LockScreenView: View {
    let state: LiveWorkoutState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(state.exercise.displayName, systemImage: state.exercise.symbolName)
                Spacer()
                ClockText(state: state)
            }
            .font(.headline)
            HStack(alignment: .firstTextBaseline) {
                RepsText(state: state)
                Spacer()
                StatusText(state: state)
            }
        }
        .foregroundStyle(.white)
    }
}

private struct RepsText: View {
    let state: LiveWorkoutState

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(state.reps)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(CountText.repsNoun(state.reps))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StatusText: View {
    let state: LiveWorkoutState

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var text: String {
        switch state.phase {
        case .preparing: String(localized: "Подход \(state.setNumber) · приготовься")
        case .active: String(localized: "Подход \(state.setNumber)")
        case .paused: String(localized: "Подход \(state.setNumber) · пауза")
        case .resting: String(localized: "Отдых после подхода \(state.setNumber)")
        case .finished(let score): String(localized: "Подход \(state.setNumber) · \(score) из 100")
        }
    }
}

/// Counts by itself, so the app doesn't have to send an update every second.
private struct ClockText: View {
    let state: LiveWorkoutState

    var body: some View {
        Group {
            if case .resting(let end) = state.phase {
                // A range must not be reversed when the rest is already over.
                Text(timerInterval: min(state.measuredAt, end)...end, countsDown: true)
            } else if let start = state.timerStart {
                Text(timerInterval: start...start.addingTimeInterval(60 * 60), countsDown: false)
            } else {
                Text(Duration.seconds(state.elapsed).formatted(.time(pattern: .minuteSecond)))
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .frame(maxWidth: 64, alignment: .trailing)
    }
}
