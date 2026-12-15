/// What the coach knows about the user. Raw values match the app's stored onboarding choices.
public struct CoachProfile: Sendable, Equatable, Codable {
    public enum Goal: String, Sendable, Codable, CaseIterable {
        case technique, strength, fitness
    }

    public enum Level: String, Sendable, Codable, CaseIterable {
        case beginner, intermediate, advanced
    }

    public var goal: Goal
    public var level: Level

    public init(goal: Goal = .technique, level: Level = .beginner) {
        self.goal = goal
        self.level = level
    }

    /// From stored raw values; anything unknown becomes the safest default.
    public init(goalRawValue: String, levelRawValue: String) {
        self.init(goal: Goal(rawValue: goalRawValue) ?? .technique, level: Level(rawValue: levelRawValue) ?? .beginner)
    }
}

extension CoachProfile {
    /// For model prompts.
    var promptText: String {
        let goalText = switch goal {
        case .technique: "улучшить технику"
        case .strength: "стать сильнее"
        case .fitness: "поддерживать форму и выносливость"
        }
        let levelText = switch level {
        case .beginner: "новичок"
        case .intermediate: "средний"
        case .advanced: "опытный"
        }
        return "Цель пользователя: \(goalText). Уровень: \(levelText)."
    }
}
