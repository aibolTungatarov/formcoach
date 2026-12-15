import Foundation
import FormEngine

/// What the coach knows about a finished set.
public struct SetSummaryInput: Sendable, Equatable, Codable {
    public var exercise: Exercise
    /// Reps counted by FormEngine.
    public var reps: Int
    /// Human-readable technique issues in Russian, one entry per occurrence
    /// (e.g. "колени заваливаются внутрь" twice if it happened in two reps).
    public var issues: [String]
    /// Overall technique score for the set, 0...100.
    public var score: Int

    public init(exercise: Exercise, reps: Int, issues: [String], score: Int) {
        self.exercise = exercise
        self.reps = reps
        self.issues = issues
        self.score = min(max(score, 0), 100)
    }
}

/// The coach's review of a set, shown on the summary screen.
public struct SetReview: Sendable, Equatable, Codable {
    public enum Source: String, Sendable, Codable {
        /// Built from fixed templates, no language model.
        case template
        /// Generated on device by Apple Foundation Models.
        case foundationModels
    }

    /// One or two sentences about the set.
    public var summary: String
    /// Concrete cues for the next set, most important first.
    public var tips: [String]
    /// Short motivating closing line.
    public var encouragement: String
    public var source: Source

    public init(summary: String, tips: [String], encouragement: String, source: Source) {
        self.summary = summary
        self.tips = tips
        self.encouragement = encouragement
        self.source = source
    }
}

/// Produces a post-set review. Implementations must be safe to call from any task.
public protocol CoachService: Sendable {
    func review(set: SetSummaryInput) async throws -> SetReview
}

/// Picks the best coach available on this device.
public enum CoachServiceFactory {
    /// Foundation Models when the on-device model is available and speaks Russian,
    /// otherwise the template coach.
    public static func make() -> any CoachService {
        #if canImport(FoundationModels)
        if FoundationModelsCoachService.isAvailable {
            return FoundationModelsCoachService(fallback: TemplateCoachService())
        }
        #endif
        return TemplateCoachService()
    }
}

extension Exercise {
    /// Russian name used in coach texts (lowercase, accusative-friendly).
    var coachName: String {
        switch self {
        case .squat: "приседания"
        case .pushUp: "отжимания"
        case .lunge: "выпады"
        }
    }
}
