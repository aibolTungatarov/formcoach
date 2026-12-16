public extension Exercise {
    /// Russian name shown in the app, its widgets and on the watch.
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
}

/// Russian noun forms after a number.
public enum RussianPlural {
    public static func form(_ n: Int, one: String, few: String, many: String) -> String {
        let n = abs(n)
        switch (n % 10, n % 100) {
        case (_, 11...14): return many
        case (1, _): return one
        case (2...4, _): return few
        default: return many
        }
    }

    public static func reps(_ n: Int) -> String {
        form(n, one: "повторение", few: "повторения", many: "повторений")
    }
}
