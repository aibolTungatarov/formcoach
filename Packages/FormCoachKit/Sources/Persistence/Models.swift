import Foundation
import FormEngine
import SwiftData

/// One workout: a sequence of sets, possibly of different exercises.
/// `WorkoutRecorder` decides which session a new set belongs to.
@Model
public final class WorkoutSession {
    @Attribute(.unique) public var id: UUID
    public var startedAt: Date
    /// End of the last saved set.
    public var endedAt: Date?
    public var note: String?

    @Relationship(deleteRule: .cascade, inverse: \ExerciseSet.session)
    public var sets: [ExerciseSet] = []

    public init(id: UUID = UUID(), startedAt: Date = .now, endedAt: Date? = nil, note: String? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.note = note
    }

    public var duration: TimeInterval? {
        endedAt.map { $0.timeIntervalSince(startedAt) }
    }

    public var totalReps: Int {
        sets.reduce(0) { $0 + $1.repCount }
    }
}

/// One set of a single exercise.
@Model
public final class ExerciseSet {
    @Attribute(.unique) public var id: UUID
    /// `Exercise.rawValue`; stored as a string so new exercises never break old data.
    public var exerciseRawValue: String
    public var order: Int
    public var startedAt: Date
    public var endedAt: Date?
    /// Active time in seconds, without pauses, so it can be less than `endedAt - startedAt`.
    public var duration: TimeInterval = 0
    /// Overall technique score for the set, 0...100.
    public var score: Int
    /// Coach review text, filled in after the set (template or Foundation Models).
    public var coachSummary: String?

    public var session: WorkoutSession?

    @Relationship(deleteRule: .cascade, inverse: \RepRecord.exerciseSet)
    public var reps: [RepRecord] = []

    public init(
        id: UUID = UUID(),
        exercise: Exercise,
        order: Int = 0,
        startedAt: Date = .now,
        endedAt: Date? = nil,
        duration: TimeInterval = 0,
        score: Int = 0,
        coachSummary: String? = nil
    ) {
        self.id = id
        self.exerciseRawValue = exercise.rawValue
        self.order = order
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.duration = duration
        self.score = score
        self.coachSummary = coachSummary
    }

    /// `nil` if the stored value is from a newer app version.
    public var exercise: Exercise? {
        Exercise(rawValue: exerciseRawValue)
    }

    public var repCount: Int { reps.count }

    public var sortedReps: [RepRecord] {
        reps.sorted { $0.index < $1.index }
    }
}

/// One repetition and the technique issues FormEngine found in it.
@Model
public final class RepRecord {
    /// 1-based position within the set.
    public var index: Int
    /// Seconds from the start of the first rep of the set.
    public var startTime: TimeInterval
    public var duration: TimeInterval
    /// Technique score of this rep, 0...100.
    public var score: Int
    /// Raw values of FormEngine's issue type (e.g. "kneesCaveIn").
    /// Stored as strings so the persistence layer doesn't depend on the rule set.
    public var issueRawValues: [String]

    public var exerciseSet: ExerciseSet?

    public init(index: Int, startTime: TimeInterval, duration: TimeInterval, score: Int, issueRawValues: [String] = []) {
        self.index = index
        self.startTime = startTime
        self.duration = duration
        self.score = score
        self.issueRawValues = issueRawValues
    }

    /// `true` when there are no technique errors; setup hints don't count.
    public var isClean: Bool {
        issueRawValues.allSatisfy { FormIssue(rawValue: $0)?.isTechniqueError == false }
    }
}
