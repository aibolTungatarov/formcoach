import AppIntents
import Ecosystem
import FeatureUI
import FormEngine

enum ExerciseOption: String, AppEnum {
    case squat, pushUp, lunge

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Упражнение"
    static let caseDisplayRepresentations: [ExerciseOption: DisplayRepresentation] = [
        .squat: DisplayRepresentation(title: "Приседания", image: .init(systemName: "figure.strengthtraining.functional")),
        .pushUp: DisplayRepresentation(title: "Отжимания", image: .init(systemName: "figure.core.training")),
        .lunge: DisplayRepresentation(title: "Выпады", image: .init(systemName: "figure.step.training")),
    ]

    var exercise: Exercise {
        switch self {
        case .squat: .squat
        case .pushUp: .pushUp
        case .lunge: .lunge
        }
    }
}

struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Начать упражнение"
    static let description = IntentDescription("Открывает камеру и начинает подход выбранного упражнения.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Упражнение", requestValueDialog: "Какое упражнение начать?")
    var exercise: ExerciseOption

    static var parameterSummary: some ParameterSummary {
        Summary("Начать \(\.$exercise)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        WorkoutRouter.shared.startWorkout(exercise.exercise)
        return .result()
    }
}

struct WeeklyTrainingIntent: AppIntent {
    static let title: LocalizedStringResource = "Тренировки за неделю"
    static let description = IntentDescription("Рассказывает, сколько подходов и повторений сделано на этой неделе.")

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let answer = try WeeklyAnswer.load()
        return .result(value: answer, dialog: "\(answer)")
    }
}

struct FormCoachShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartWorkoutIntent(),
            phrases: [
                "Начни \(\.$exercise) в \(.applicationName)",
                "Начать \(\.$exercise) в \(.applicationName)",
                "Начни тренировку в \(.applicationName)",
            ],
            shortTitle: "Начать упражнение",
            systemImageName: "figure.strengthtraining.functional"
        )
        AppShortcut(
            intent: WeeklyTrainingIntent(),
            phrases: [
                "Сколько я тренировался на этой неделе в \(.applicationName)",
                "Сколько я тренировалась на этой неделе в \(.applicationName)",
                "Мои тренировки за неделю в \(.applicationName)",
            ],
            shortTitle: "Тренировки за неделю",
            systemImageName: "chart.bar.fill"
        )
    }
}
