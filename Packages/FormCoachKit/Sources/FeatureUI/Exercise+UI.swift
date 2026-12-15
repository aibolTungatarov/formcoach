import FormEngine

public extension Exercise {
    /// Russian name shown in the UI.
    var displayName: String {
        switch self {
        case .squat: "Приседания"
        case .pushUp: "Отжимания"
        case .lunge: "Выпады"
        }
    }

    /// SF Symbol for the exercise.
    var symbolName: String {
        switch self {
        case .squat: "figure.strengthtraining.functional"
        case .pushUp: "figure.core.training"
        case .lunge: "figure.step.training"
        }
    }

    /// Where to put the phone so the pose detector sees the important joints.
    var cameraHint: String {
        switch self {
        case .squat: "Камера сбоку, 2–3 м, на уровне пояса"
        case .pushUp: "Камера сбоку на полу, 2 м"
        case .lunge: "Камера сбоку, 3 м, видно всё тело"
        }
    }

    /// Short description of what the coach checks.
    /// Named `shortDescription` to avoid clashing with `CustomStringConvertible.description`.
    var shortDescription: String {
        switch self {
        case .squat: "Глубина, положение коленей и наклон спины"
        case .pushUp: "Прямая линия корпуса и амплитуда в локтях"
        case .lunge: "Угол в коленях и устойчивость корпуса"
        }
    }
}
