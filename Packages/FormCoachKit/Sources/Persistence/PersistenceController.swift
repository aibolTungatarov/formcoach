import Foundation
import SwiftData

/// Builds the app's SwiftData container.
public enum PersistenceController {
    /// All persistent model types, in one place for the container and migrations.
    public static var modelTypes: [any PersistentModel.Type] {
        [WorkoutSession.self, ExerciseSet.self, RepRecord.self]
    }

    public static var schema: Schema {
        Schema(modelTypes)
    }

    /// - Parameter inMemory: `true` for previews and tests: nothing is written to disk.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
