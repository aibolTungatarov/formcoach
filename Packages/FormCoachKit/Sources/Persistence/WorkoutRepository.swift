import Foundation
import FormEngine
import SwiftData

/// Immutable copy of a saved set that can leave the model context.
///
/// Raw values written by a newer app version are kept: `exercise` / `issue` are `nil` for them.
public struct WorkoutSetSnapshot: Identifiable, Hashable, Sendable {
    public struct Rep: Identifiable, Hashable, Sendable {
        /// 1-based position within the set.
        public let index: Int
        /// Seconds from the start of the first rep.
        public let startTime: TimeInterval
        public let duration: TimeInterval
        /// 0...100.
        public let score: Int
        public let issueRawValues: [String]

        public var id: Int { index }

        /// Issues this app version knows.
        public var issues: [FormIssue] { issueRawValues.compactMap(FormIssue.init(rawValue:)) }

        public init(index: Int, startTime: TimeInterval, duration: TimeInterval, score: Int, issueRawValues: [String]) {
            self.index = index
            self.startTime = startTime
            self.duration = duration
            self.score = score
            self.issueRawValues = issueRawValues
        }
    }

    /// In how many reps of the set an issue occurred.
    public struct IssueCount: Identifiable, Hashable, Sendable {
        public let rawValue: String
        public let count: Int

        public var id: String { rawValue }
        public var issue: FormIssue? { FormIssue(rawValue: rawValue) }

        public init(rawValue: String, count: Int) {
            self.rawValue = rawValue
            self.count = count
        }
    }

    public let id: UUID
    public let exerciseRawValue: String
    /// When the set started.
    public let date: Date
    /// Active time in seconds, without pauses.
    public let duration: TimeInterval
    /// 0...100, as stored when the set was saved.
    public let score: Int
    /// In order of `index`.
    public let reps: [Rep]
    public let coachSummary: String?

    public var exercise: Exercise? { Exercise(rawValue: exerciseRawValue) }

    /// Most frequent first; ties are ordered by raw value. Includes setup hints and unknown issues.
    public var issueCounts: [IssueCount] {
        var counts: [String: Int] = [:]
        for rep in reps {
            for raw in Set(rep.issueRawValues) { counts[raw, default: 0] += 1 }
        }
        return counts
            .map { IssueCount(rawValue: $0.key, count: $0.value) }
            .sorted { ($1.count, $0.rawValue) < ($0.count, $1.rawValue) }
    }

    public init(
        id: UUID,
        exerciseRawValue: String,
        date: Date,
        duration: TimeInterval,
        score: Int,
        reps: [Rep],
        coachSummary: String? = nil
    ) {
        self.id = id
        self.exerciseRawValue = exerciseRawValue
        self.date = date
        self.duration = duration
        self.score = score
        self.reps = reps
        self.coachSummary = coachSummary
    }

    /// Copies a set; call it where the set's context lives.
    public init(_ set: ExerciseSet) {
        self.init(
            id: set.id,
            exerciseRawValue: set.exerciseRawValue,
            date: set.startedAt,
            duration: set.duration,
            score: set.score,
            reps: set.sortedReps.map {
                Rep(
                    index: $0.index,
                    startTime: $0.startTime,
                    duration: $0.duration,
                    score: $0.score,
                    issueRawValues: $0.issueRawValues
                )
            },
            coachSummary: set.coachSummary
        )
    }
}

public enum WorkoutRepositoryError: Error, Equatable {
    case setNotFound(UUID)
}

/// Reads saved sets as value snapshots.
@MainActor
public struct WorkoutRepository {
    private let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    /// Latest sets, newest first. Empty when `limit` is not positive.
    public func recentSets(limit: Int = 20) throws -> [WorkoutSetSnapshot] {
        guard limit > 0 else { return [] }
        return try context.fetch(Self.recentSetsDescriptor(limit: limit)).map(WorkoutSetSnapshot.init)
    }

    /// Sets started at `date` or later, newest first.
    public func sets(since date: Date) throws -> [WorkoutSetSnapshot] {
        try context.fetch(Self.setsDescriptor(since: date)).map(WorkoutSetSnapshot.init)
    }

    public func set(id: UUID) throws -> WorkoutSetSnapshot? {
        try model(id: id).map(WorkoutSetSnapshot.init)
    }

    /// Stores the coach's text; throws `WorkoutRepositoryError.setNotFound` for an unknown id.
    public func saveCoachSummary(_ text: String, forSet id: UUID) throws {
        guard let set = try model(id: id) else { throw WorkoutRepositoryError.setNotFound(id) }
        let previous = set.coachSummary
        set.coachSummary = text
        do {
            try context.save()
        } catch {
            set.coachSummary = previous
            throw error
        }
    }

    private func model(id: UUID) throws -> ExerciseSet? {
        var descriptor = FetchDescriptor<ExerciseSet>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    // MARK: - Descriptors, shared with `@Query`

    public static func recentSetsDescriptor(limit: Int) -> FetchDescriptor<ExerciseSet> {
        var descriptor = FetchDescriptor<ExerciseSet>(sortBy: newestFirst)
        descriptor.fetchLimit = limit
        descriptor.relationshipKeyPathsForPrefetching = [\.reps]
        return descriptor
    }

    public static func setsDescriptor(since date: Date) -> FetchDescriptor<ExerciseSet> {
        var descriptor = FetchDescriptor<ExerciseSet>(
            predicate: #Predicate { $0.startedAt >= date },
            sortBy: newestFirst
        )
        descriptor.relationshipKeyPathsForPrefetching = [\.reps]
        return descriptor
    }

    private static var newestFirst: [SortDescriptor<ExerciseSet>] {
        [SortDescriptor(\.startedAt, order: .reverse), SortDescriptor(\.order, order: .reverse)]
    }
}
