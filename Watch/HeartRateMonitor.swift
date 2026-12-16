import Foundation
import HealthKit
import Observation

/// Runs a workout session, which keeps the app awake and the heart rate sensor on.
///
/// The workout itself is discarded: the phone knows the sets and saves them to Health, and a
/// second workout would count the same calories twice.
@MainActor
@Observable
final class HeartRateMonitor: NSObject {
    /// `nil` until the first measurement, or when the user doesn't allow reading it.
    private(set) var beatsPerMinute: Int?

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    /// Whether the workout is still wanted after the permission sheet.
    @ObservationIgnored private var isWanted = false

    func start() {
        guard !isWanted, HKHealthStore.isHealthDataAvailable() else { return }
        isWanted = true
        Task {
            do {
                try await store.requestAuthorization(
                    toShare: [.workoutType()], read: [HKQuantityType(.heartRate)]
                )
                guard isWanted, session == nil else { return }
                try await begin()
            } catch {
                // Reps are still shown without the heart rate; the next set tries again.
                stop()
            }
        }
    }

    func stop() {
        isWanted = false
        beatsPerMinute = nil
        session?.end()
        builder?.discardWorkout()
        session = nil
        builder = nil
    }

    private func begin() async throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .functionalStrengthTraining
        configuration.locationType = .indoor
        let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        builder.delegate = self
        self.session = session
        self.builder = builder
        session.startActivity(with: .now)
        try await builder.beginCollection(at: .now)
    }
}

extension HeartRateMonitor: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        let type = HKQuantityType(.heartRate)
        guard collectedTypes.contains(type),
              let quantity = workoutBuilder.statistics(for: type)?.mostRecentQuantity() else { return }
        let value = Int(quantity.doubleValue(for: .count().unitDivided(by: .minute())).rounded())
        Task { @MainActor in
            if session != nil { beatsPerMinute = value }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
