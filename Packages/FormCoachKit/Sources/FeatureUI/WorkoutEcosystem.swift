import Ecosystem
import Foundation
import Observation
import Persistence
import SwiftData
import SwiftUI
import WidgetKit
import WorkoutLink

/// Everything that shows or keeps a workout outside the app: Live Activity, watch, widgets, Health.
@MainActor
@Observable
final class WorkoutEcosystem {
    /// One per process: the watch session has a single delegate.
    static let shared = WorkoutEcosystem.system()

    let health: HealthSync
    @ObservationIgnored let broadcaster: WorkoutBroadcaster
    @ObservationIgnored private let reloadWidgets: () -> Void
    /// The last button pressed on the watch. Screens react to its change, so each press is new.
    private(set) var watchPress: WatchPress?

    struct WatchPress: Equatable {
        let id = UUID()
        let command: WatchCommand
    }

    init(health: HealthSync, sinks: [any WorkoutStateSink] = [], reloadWidgets: @escaping () -> Void = {}) {
        self.health = health
        broadcaster = WorkoutBroadcaster(sinks: sinks)
        self.reloadWidgets = reloadWidgets
    }

    private static func system() -> WorkoutEcosystem {
        #if os(iOS)
        let health = HealthSync(store: SystemHealthStore())
        var sinks: [any WorkoutStateSink] = [LiveActivityController(host: SystemLiveActivityHost())]
        let watch = PhoneWatchLink(health: health)
        if let watch { sinks.append(watch) }
        let ecosystem = WorkoutEcosystem(health: health, sinks: sinks) { WidgetCenter.shared.reloadAllTimelines() }
        watch?.onCommand = { [weak ecosystem] in ecosystem?.receive($0) }
        return ecosystem
        #else
        WorkoutEcosystem(health: HealthSync(store: UnavailableHealthStore()))
        #endif
    }

    func receive(_ command: WatchCommand) {
        watchPress = WatchPress(command: command)
    }

    /// Call after a set was saved. Does nothing for a report that isn't in the store.
    func setWasSaved(_ id: UUID, in context: ModelContext) async {
        guard let session = try? WorkoutRepository(context: context).session(containingSet: id) else { return }
        reloadWidgets()
        await health.save(session)
    }
}

extension LiveWorkoutSession {
    /// Does what was asked on the watch, if it still makes sense: the set may have changed since.
    /// - Parameter finish: ends and saves the set.
    func perform(_ command: WatchCommand, finish: () -> Void) {
        switch (command, phase) {
        case (.start, .positioning): startCounting()
        case (.pause, .running): pause()
        case (.resume, .running): resume()
        case (.finish, .running) where repCount > 0: finish()
        default: break
        }
    }

    /// What to show outside the app; `nil` when there is no set to show.
    /// - Parameters:
    ///   - score: the score of the finished set, once there is one.
    ///   - restEnd: when the rest after the finished set ends; `nil` if it is over.
    ///   - isInBackground: the camera is off then, so nothing is counted.
    func liveState(score: Int? = nil, restEnd: Date? = nil, isInBackground: Bool = false) -> LiveWorkoutState? {
        let livePhase: LiveWorkoutState.Phase
        switch phase {
        case .idle, .starting, .cameraDenied, .failed: return nil
        case .positioning: livePhase = .preparing
        case .running: livePhase = isPaused || isInBackground ? .paused : .active
        // Without a score the set is waiting to be saved.
        case .stopped: livePhase = restEnd.map { .resting(until: $0) } ?? score.map { .finished(score: $0) } ?? .paused
        }
        return LiveWorkoutState(
            exercise: exercise, setNumber: setNumber, reps: repCount, phase: livePhase, elapsed: elapsed
        )
    }
}

extension View {
    /// Mirrors the set on the Lock Screen and the watch; after it is saved, updates widgets and Health.
    /// While the report is open, `showsRestOutsideApp` takes over.
    /// Buttons on the watch control the set too.
    func showsWorkoutOutsideApp(
        session: LiveWorkoutSession, report: SetReport?, finish: @escaping () -> Void
    ) -> some View {
        modifier(WorkoutOutsideApp(session: session, report: report, finish: finish))
    }

    /// For the rest bar: shows the rest on the Lock Screen and the watch, then the result of the set.
    /// - Parameter onNext: starts the next set; the watch has a button for it.
    func showsRestOutsideApp(
        session: LiveWorkoutSession, score: Int, rest: RestTimer, onNext: @escaping () -> Void
    ) -> some View {
        modifier(RestOutsideApp(session: session, score: score, rest: rest, onNext: onNext))
    }
}

private struct WorkoutOutsideApp: ViewModifier {
    let session: LiveWorkoutSession
    let report: SetReport?
    let finish: () -> Void
    @Environment(WorkoutEcosystem.self) private var ecosystem: WorkoutEcosystem?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    /// Everything that requires an update, so without the time, which changes with every frame.
    private struct Trigger: Equatable {
        var phase: LiveWorkoutSession.Phase
        var isPaused: Bool
        var reps: Int
        var isInBackground: Bool
    }

    private var trigger: Trigger {
        Trigger(
            phase: session.phase, isPaused: session.isPaused, reps: session.repCount,
            isInBackground: scenePhase == .background
        )
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: trigger) {
                WorkoutRouter.shared.hasUnsavedReps = report == nil && session.repCount > 0
                guard report == nil else { return }
                ecosystem?.broadcaster.send(session.liveState(isInBackground: trigger.isInBackground))
            }
            .onChange(of: ecosystem?.watchPress) { _, press in
                // In the background the camera is off, so there is nothing to control.
                guard let press, report == nil, scenePhase == .active else { return }
                session.perform(press.command, finish: finish)
            }
            .onChange(of: report) {
                guard let report else { return }
                Task { await ecosystem?.setWasSaved(report.id, in: modelContext) }
            }
            .onDisappear {
                // The report covers this screen too, but the workout goes on there.
                guard report == nil else { return }
                WorkoutRouter.shared.hasUnsavedReps = false
                ecosystem?.broadcaster.send(nil)
            }
    }
}

private struct RestOutsideApp: ViewModifier {
    let session: LiveWorkoutSession
    let score: Int
    let rest: RestTimer
    let onNext: () -> Void
    @Environment(WorkoutEcosystem.self) private var ecosystem: WorkoutEcosystem?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
        .onChange(of: ecosystem?.watchPress) { _, press in
            guard press?.command == .start, scenePhase == .active else { return }
            onNext()
        }
        .task(id: rest.endsAt) {
            let left = rest.endsAt.timeIntervalSinceNow
            if left > 0 {
                ecosystem?.broadcaster.send(session.liveState(score: score, restEnd: rest.endsAt))
                do { try await Task.sleep(for: .seconds(left)) } catch { return }
            }
            ecosystem?.broadcaster.send(session.liveState(score: score))
        }
    }
}
