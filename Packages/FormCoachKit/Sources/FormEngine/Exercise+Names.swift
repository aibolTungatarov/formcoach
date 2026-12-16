public extension Exercise {
    /// Name shown in the app, its widgets and on the watch.
    var displayName: String {
        switch self {
        case .squat: localized(ru: "Приседания", en: "Squats")
        case .pushUp: localized(ru: "Отжимания", en: "Push-ups")
        case .lunge: localized(ru: "Выпады", en: "Lunges")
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
}
