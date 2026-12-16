import Foundation
import Observation
import Persistence

/// Saves workouts to Health once the user has agreed to it.
@MainActor
@Observable
public final class HealthSync {
    public enum Status: Equatable, Sendable {
        /// This device has no Health.
        case unavailable
        /// The user hasn't been asked or hasn't answered.
        case undecided
        case on
        /// Switched on here, but writing is not allowed in the Health app.
        case denied
        case off
    }

    public static let preferenceKey = "healthSyncEnabled"

    public private(set) var status: Status
    /// The last workout could not be saved.
    public private(set) var hasFailed = false

    @ObservationIgnored private let store: any HealthStoring
    @ObservationIgnored private let defaults: UserDefaults
    /// Saves go one after another, so a newer version of a workout is never overtaken.
    @ObservationIgnored private var lastSave: Task<Void, Never>?

    public init(store: any HealthStoring, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        status = .unavailable
        refresh()
    }

    /// Permissions can change in the Health app at any time.
    public func refresh() {
        status = if !store.isAvailable {
            .unavailable
        } else {
            switch defaults.object(forKey: Self.preferenceKey) as? Bool {
            case nil: .undecided
            case false?: .off
            case true?: store.canSaveWorkouts() ? .on : .denied
            }
        }
    }

    /// Asks for permission and saves `session`, if there is one, right away.
    public func enable(saving session: WorkoutSessionSnapshot? = nil) async {
        guard store.isAvailable else { return }
        do {
            try await store.requestAuthorization()
        } catch {
            // The sheet could not be shown: the question stays open.
            hasFailed = true
            return
        }
        defaults.set(true, forKey: Self.preferenceKey)
        hasFailed = false
        refresh()
        if let session { await save(session) }
    }

    public func disable() {
        defaults.set(false, forKey: Self.preferenceKey)
        hasFailed = false
        refresh()
    }

    /// Does nothing unless the user has switched Health on. Saving a workout again after the
    /// next set replaces its previous version.
    public func save(_ session: WorkoutSessionSnapshot) async {
        refresh()
        guard status == .on else { return }
        let previous = lastSave
        let save = Task {
            await previous?.value
            guard let workout = HealthWorkout(session: session, bodyMass: await store.latestBodyMass()) else { return }
            do {
                try await store.save(workout)
                hasFailed = false
            } catch {
                hasFailed = true
            }
        }
        lastSave = save
        await save.value
    }

    func startWatchApp() async {
        guard status == .on else { return }
        // No watch, or it is out of reach: the workout goes on without it.
        try? await store.startWatchApp()
    }
}
