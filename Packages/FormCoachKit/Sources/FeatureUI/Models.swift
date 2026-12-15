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
    /// Id of the saved set, when there is one.
    public let id: UUID
    public let exercise: Exercise
    public let date: Date
    public let duration: TimeInterval
    public let reps: [RepResult]
    /// 0...100. For a saved set it is the stored score, so every screen shows the same number.
    public let score: Int
    /// Coach review saved with the set, if any.
    public let coachSummary: String?

    /// - Parameter score: pass the stored score of a saved set; by default it is computed from `reps`.
    public init(
        id: UUID = UUID(),
        exercise: Exercise,
        date: Date,
        duration: TimeInterval,
        reps: [RepResult],
        score: Int? = nil,
        coachSummary: String? = nil
    ) {
        self.id = id
        self.exercise = exercise
        self.date = date
        self.duration = duration
        self.reps = reps
        self.score = score ?? TechniqueScoring.setScore(repScores: reps.map(\.score))
        self.coachSummary = coachSummary
    }
}

/// Aggregated stats for one week, for the progress charts.
public struct WeeklyStat: Identifiable, Hashable, Sendable {
    public let weekStart: Date
    public let reps: Int
    /// Average technique score, `nil` for a week without training.
    public let score: Double?

    public var id: Date { weekStart }

    public init(weekStart: Date, reps: Int, score: Double?) {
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
