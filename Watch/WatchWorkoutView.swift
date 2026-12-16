import FormEngine
import SwiftUI
import WorkoutLink

struct WatchWorkoutView: View {
    let model: WatchWorkoutModel

    var body: some View {
        if let state = model.feed.state {
            VStack(spacing: 4) {
                Text(state.exercise.displayName)
                    .font(.headline)
                Text("\(state.reps)")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: state.reps)
                    .accessibilityLabel(CountText.reps(state.reps))
                status(state)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label {
                    Text(model.heartRate.beatsPerMinute.map { "\($0)" } ?? "—").monospacedDigit()
                } icon: {
                    Image(systemName: "heart.fill").foregroundStyle(.red)
                }
                .font(.title3)
                .accessibilityLabel(model.heartRate.beatsPerMinute.map { String(localized: "Пульс \($0)") } ?? String(localized: "Пульс неизвестен"))
                HStack {
                    ForEach(state.commands, id: \.self) { command in
                        Button(command.title, systemImage: command.symbolName) { model.send(command) }
                            .labelStyle(.iconOnly)
                    }
                }
                .disabled(!model.isPhoneReachable)
            }
        } else {
            ContentUnavailableView(
                "Нет тренировки",
                systemImage: "iphone",
                description: Text("Начни подход в FormCoach на iPhone.")
            )
        }
    }

    @ViewBuilder
    private func status(_ state: LiveWorkoutState) -> some View {
        switch state.phase {
        case .preparing: Text("Приготовься")
        case .active:
            if let start = state.timerStart {
                Text(timerInterval: start...start.addingTimeInterval(60 * 60), countsDown: false).monospacedDigit()
            }
        case .paused: Text("Пауза")
        case .resting(let end): Text("Отдых \(Text(timerInterval: min(state.measuredAt, end)...end, countsDown: true))")
        case .finished(let score): Text("Подход \(state.setNumber): \(score) из 100")
        }
    }
}

extension WatchCommand {
    fileprivate var title: String {
        switch self {
        case .start: String(localized: "Начать подход")
        case .pause: String(localized: "Пауза")
        case .resume: String(localized: "Продолжить")
        case .finish: String(localized: "Завершить")
        }
    }

    fileprivate var symbolName: String {
        switch self {
        case .start, .resume: "play.fill"
        case .pause: "pause.fill"
        case .finish: "flag.checkered"
        }
    }
}
