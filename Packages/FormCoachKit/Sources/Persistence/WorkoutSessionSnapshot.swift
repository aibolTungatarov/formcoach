import Foundation
import SwiftData

/// Immutable copy of a whole workout.
public struct WorkoutSessionSnapshot: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let startedAt: Date
    /// End of the last set.
    public let endedAt: Date
    /// In the order they were done.
    public let sets: [WorkoutSetSnapshot]

    public init(id: UUID, startedAt: Date, endedAt: Date, sets: [WorkoutSetSnapshot]) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.sets = sets
    }
}

extension WorkoutRepository {
    /// The workout a saved set belongs to.
    public func session(containingSet id: UUID) throws -> WorkoutSessionSnapshot? {
        var descriptor = FetchDescriptor<ExerciseSet>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let session = try context.fetch(descriptor).first?.session else { return nil }
        return WorkoutSessionSnapshot(
            id: session.id,
            startedAt: session.startedAt,
            endedAt: session.endedAt ?? session.startedAt,
            sets: session.sets.sorted { $0.order < $1.order }.map(WorkoutSetSnapshot.init)
        )
    }
}
