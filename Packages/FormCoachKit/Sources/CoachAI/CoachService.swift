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

/// A step of a streamed review. `review` always holds everything received so far.
public struct SetReviewUpdate: Sendable, Equatable {
    public var review: SetReview
    /// `true` for the last update. Its source may differ from the partial ones:
    /// when generation fails midway, the final review comes from the template.
    public var isFinal: Bool

    public init(review: SetReview, isFinal: Bool) {
        self.review = review
        self.isFinal = isFinal
    }
}

/// Produces a post-set review. Implementations must be safe to call from any task.
/// Throws `CancellationError` when cancelled; other failures should end in a fallback review.
public protocol CoachService: Sendable {
    func review(set: SetSummaryInput) async throws -> SetReview

    /// The same review, delivered progressively. Ends with one final update. If the consuming task
    /// is cancelled, the stream ends without a final update and generation stops.
    func reviewStream(set: SetSummaryInput) -> AsyncThrowingStream<SetReviewUpdate, any Error>
}

extension CoachService {
    /// For coaches that have nothing to show until they are done.
    public func reviewStream(set: SetSummaryInput) -> AsyncThrowingStream<SetReviewUpdate, any Error> {
        cancellableStream { yield in
            yield(SetReviewUpdate(review: try await review(set: set), isFinal: true))
        }
    }
}

/// Picks the best coach available on this device.
public enum CoachServiceFactory {
    /// The on-device model when it is available and supports Russian, otherwise the template coach.
    public static func make(model: any CoachLanguageModel = CoachModelFactory.make()) -> any CoachService {
        guard model.status == .ready else { return TemplateCoachService() }
        return FoundationModelsCoachService(fallback: TemplateCoachService(), model: model)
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
