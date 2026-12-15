import Foundation
import FormEngine

/// Training goal chosen during onboarding.
public enum TrainingGoal: String, CaseIterable, Identifiable, Sendable {
    case technique, strength, fitness

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .technique: "Техника"
        case .strength: "Сила"
        case .fitness: "Форма"
        }
    }
}

/// Self-reported experience level chosen during onboarding.
public enum TrainingLevel: String, CaseIterable, Identifiable, Sendable {
    case beginner, intermediate, advanced

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .beginner: "Новичок"
        case .intermediate: "Средний"
        case .advanced: "Опытный"
        }
    }
}

/// One repetition in a finished set (UI model).
public struct RepResult: Identifiable, Hashable, Sendable {
    public let number: Int
    public let score: Int
    public let issues: [String]

    public var id: Int { number }

    public init(number: Int, score: Int, issues: [String]) {
        self.number = number
        self.score = score
        self.issues = issues
    }
}

/// Summary of a finished set (UI model).
public struct SetReport: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let exercise: Exercise
    public let date: Date
    public let duration: TimeInterval
    public let reps: [RepResult]

    public init(id: UUID = UUID(), exercise: Exercise, date: Date, duration: TimeInterval, reps: [RepResult]) {
        self.id = id
        self.exercise = exercise
        self.date = date
        self.duration = duration
        self.reps = reps
    }

    /// Average rep score, 0...100.
    public var score: Int {
        guard !reps.isEmpty else { return 0 }
        let total = reps.reduce(0) { $0 + $1.score }
        return Int((Double(total) / Double(reps.count)).rounded())
    }
}

/// Aggregated stats for one week, for the progress charts.
public struct WeeklyStat: Identifiable, Sendable {
    public let weekStart: Date
    public let reps: Int
    public let score: Double

    public var id: Date { weekStart }

    public init(weekStart: Date, reps: Int, score: Double) {
        self.weekStart = weekStart
        self.reps = reps
        self.score = score
    }
}

/// A message in the coach chat.
public struct ChatMessage: Identifiable, Sendable {
    public let id: Int
    public let isFromUser: Bool
    public let text: String

    public init(id: Int, isFromUser: Bool, text: String) {
        self.id = id
        self.isFromUser = isFromUser
        self.text = text
    }
}
