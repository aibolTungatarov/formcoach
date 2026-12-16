import Foundation
import SwiftData

/// First version of the store. When a stored property changes in a way SwiftData can't migrate
/// on its own, freeze copies of these models here and add `SchemaV2` plus a migration stage.
public enum SchemaV1: VersionedSchema {
    public static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    public static var models: [any PersistentModel.Type] {
        [WorkoutSession.self, ExerciseSet.self, RepRecord.self]
    }
}

enum WorkoutMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

/// Builds the app's SwiftData container.
public enum PersistenceController {
    /// All persistent model types, in one place for the container and migrations.
    public static var modelTypes: [any PersistentModel.Type] { SchemaV1.models }

    public static var schema: Schema {
        Schema(versionedSchema: SchemaV1.self)
    }

    /// - Parameter inMemory: `true` for previews and tests: nothing is written to disk.
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        guard inMemory else { return try makeContainer(url: StoreLocation.current.prepareForApp()) }
        // CloudKit is off explicitly: it doesn't support unique attributes.
        return try makeContainer(ModelConfiguration(
            schema: schema, isStoredInMemoryOnly: true, groupContainer: .none, cloudKitDatabase: .none
        ))
    }

    /// The existing store for widgets and intents, which never create or change it. `nil` before
    /// the app's first launch, and in widgets of a build without the App Group.
    public static func makeReadOnlyContainer(at location: StoreLocation = .current) throws -> ModelContainer? {
        guard let url = location.existingURL else { return nil }
        return try makeContainer(ModelConfiguration(
            schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none
        ))
    }

    /// Opens or creates the store at `url`. An unreadable file is left untouched and the error is thrown.
    public static func makeContainer(url: URL) throws -> ModelContainer {
        try makeContainer(ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
    }

    private static func makeContainer(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: schema, migrationPlan: WorkoutMigrationPlan.self, configurations: [configuration])
    }
}
