import Foundation
import FormEngine

/// Read-only access to finished sets. Declared here so the coach does not depend on the storage module.
public protocol WorkoutHistoryProviding: Sendable {
    /// Up to `limit` most recent sets.
    func recentSets(limit: Int) async throws -> [WorkoutHistoryEntry]
}

/// One finished set as the coach sees it.
public struct WorkoutHistoryEntry: Sendable, Equatable, Codable {
    public var id: UUID
    public var date: Date
    public var exercise: Exercise
    public var reps: Int
    /// Technique score, 0...100.
    public var score: Int
    /// Russian issue titles, one per occurrence.
    public var issues: [String]
    public var duration: TimeInterval

    public init(
        id: UUID,
        date: Date,
        exercise: Exercise,
        reps: Int,
        score: Int,
        issues: [String],
        duration: TimeInterval
    ) {
        self.id = id
        self.date = date
        self.exercise = exercise
        self.reps = reps
        self.score = score
        self.issues = issues
        self.duration = duration
    }
}

/// History with no sets: the default until storage is connected.
public struct EmptyWorkoutHistory: WorkoutHistoryProviding {
    public init() {}

    public func recentSets(limit: Int) async throws -> [WorkoutHistoryEntry] { [] }
}

extension WorkoutHistoryProviding {
    /// Newest-first sets, never more than `limit`, whatever order or amount the provider returns.
    func latest(_ limit: Int, exercise: Exercise? = nil) async throws -> [WorkoutHistoryEntry] {
        guard limit > 0 else { return [] }
        // When filtering, look further back so that other exercises don't crowd out the wanted one.
        let fetched = try await recentSets(limit: exercise == nil ? limit : limit * Exercise.allCases.count * 2)
        let wanted = fetched
            .filter { exercise == nil || $0.exercise == exercise }
            .sorted { $0.date > $1.date }
        return Array(wanted.prefix(limit))
    }
}
