import FormEngine
import Foundation
import Persistence

/// A workout as it is written to Health.
public struct HealthWorkout: Equatable, Sendable {
    /// Same for every version of one workout, so Health replaces the previous version.
    public var id: UUID
    /// Grows with every set.
    public var version: Int
    public var start: Date
    public var end: Date
    /// Estimate of the active energy, without what the body spends at rest.
    public var kilocalories: Double

    /// Used when Health has no body mass or the user doesn't share it.
    public static let defaultBodyMass = 70.0

    /// `nil` when there is nothing worth saving.
    public init?(session: WorkoutSessionSnapshot, bodyMass: Double?) {
        let sets = session.sets.filter { !$0.reps.isEmpty }
        guard !sets.isEmpty else { return nil }
        id = session.id
        version = sets.count
        start = session.startedAt
        // Health rejects an empty interval.
        end = max(session.endedAt, session.startedAt.addingTimeInterval(1))
        let mass = bodyMass.flatMap { (20...400).contains($0) ? $0 : nil } ?? Self.defaultBodyMass
        // MET minus 1, because 1 MET is spent at rest anyway. Only active time counts.
        kilocalories = sets.reduce(0) { total, set in
            total + (Self.metabolicEquivalent(of: set.exercise) - 1) * mass * max(0, set.duration) / 3600
        }
    }

    /// Approximate values for moderate effort from the Compendium of Physical Activities.
    static func metabolicEquivalent(of exercise: Exercise?) -> Double {
        switch exercise {
        case .squat: 5.0
        case .lunge: 4.0
        case .pushUp, nil: 3.8
        }
    }
}

/// The part of HealthKit the app uses.
public protocol HealthStoring: Sendable {
    var isAvailable: Bool { get }
    /// Shows the system sheet the first time; later calls return at once.
    func requestAuthorization() async throws
    /// `false` when the user doesn't allow the app to write workouts.
    func canSaveWorkouts() -> Bool
    /// Kilograms; `nil` when unknown or not shared: Health doesn't tell these apart.
    func latestBodyMass() async -> Double?
    func save(_ workout: HealthWorkout) async throws
    /// Opens the watch app in workout mode.
    func startWatchApp() async throws
}

/// For previews and devices without Health.
public struct UnavailableHealthStore: HealthStoring {
    public init() {}
    public var isAvailable: Bool { false }
    public func requestAuthorization() async throws {}
    public func canSaveWorkouts() -> Bool { false }
    public func latestBodyMass() async -> Double? { nil }
    public func save(_ workout: HealthWorkout) async throws {}
    public func startWatchApp() async throws {}
}

#if os(iOS)
import HealthKit

public struct SystemHealthStore: HealthStoring {
    private let store = HKHealthStore()
    private static let energyType = HKQuantityType(.activeEnergyBurned)
    private static let massType = HKQuantityType(.bodyMass)

    public init() {}

    public var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    public func requestAuthorization() async throws {
        try await store.requestAuthorization(
            toShare: [HKQuantityType.workoutType(), Self.energyType], read: [Self.massType]
        )
    }

    public func canSaveWorkouts() -> Bool {
        store.authorizationStatus(for: .workoutType()) == .sharingAuthorized
    }

    public func latestBodyMass() async -> Double? {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.massType)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        return try? await query.result(for: store).first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }

    public func save(_ workout: HealthWorkout) async throws {
        let builder = HKWorkoutBuilder(healthStore: store, configuration: Self.configuration, device: .local())
        do {
            try await builder.beginCollection(at: workout.start)
            if workout.kilocalories > 0, store.authorizationStatus(for: Self.energyType) == .sharingAuthorized {
                try await builder.addSamples([HKQuantitySample(
                    type: Self.energyType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: workout.kilocalories),
                    start: workout.start,
                    end: workout.end,
                    // Without its own identifier the energy of the replaced version would be counted too.
                    metadata: Self.metadata(id: "\(workout.id).energy", version: workout.version)
                )])
            }
            try await builder.addMetadata(
                Self.metadata(id: workout.id.uuidString, version: workout.version)
                    .merging([HKMetadataKeyIndoorWorkout: true]) { first, _ in first }
            )
            try await builder.endCollection(at: workout.end)
            _ = try await builder.finishWorkout()
        } catch {
            builder.discardWorkout()
            throw error
        }
    }

    public func startWatchApp() async throws {
        try await store.startWatchApp(toHandle: Self.configuration)
    }

    private static var configuration: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .functionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }

    private static func metadata(id: String, version: Int) -> [String: Any] {
        [HKMetadataKeySyncIdentifier: id, HKMetadataKeySyncVersion: version]
    }
}
#endif
