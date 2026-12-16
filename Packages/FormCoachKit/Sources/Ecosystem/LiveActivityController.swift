import FormEngine
import Foundation
import WorkoutLink

/// The part of ActivityKit the app uses.
public protocol LiveActivityHost: Sendable {
    /// Ends whatever is still shown and starts a new activity.
    func start(_ state: LiveWorkoutState) async throws
    func update(_ state: LiveWorkoutState) async
    /// - Parameter state: the last thing to show, or `nil` to remove the activity at once.
    func end(_ state: LiveWorkoutState?) async
}

/// Keeps one Live Activity in step with the workout.
@MainActor
public final class LiveActivityController: WorkoutStateSink {
    enum Command: Equatable {
        case start(LiveWorkoutState)
        case update(LiveWorkoutState)
        case end(LiveWorkoutState?)
    }

    private let commands: AsyncStream<Command>.Continuation
    private var shown: LiveWorkoutState?

    public init(host: any LiveActivityHost) {
        let (stream, continuation) = AsyncStream.makeStream(of: Command.self)
        commands = continuation
        // One consumer keeps the order: an update must not overtake the start.
        Task {
            // An activity outlives the app if it was killed during a set.
            await host.end(nil)
            for await command in stream {
                switch command {
                case .start(let state): try? await host.start(state)
                case .update(let state): await host.update(state)
                case .end(let state): await host.end(state)
                }
            }
        }
    }

    deinit { commands.finish() }

    public func update(_ state: LiveWorkoutState?) {
        guard let command = Self.command(for: state, shown: shown) else { return }
        if case .end = command { shown = nil } else { shown = state }
        commands.yield(command)
    }

    static func command(for state: LiveWorkoutState?, shown: LiveWorkoutState?) -> Command? {
        guard let state else { return shown == nil ? nil : .end(nil) }
        if case .finished = state.phase { return shown == nil ? nil : .end(state) }
        guard let shown else { return .start(state) }
        // The exercise is a fixed attribute of an activity.
        return shown.exercise == state.exercise ? .update(state) : .start(state)
    }
}

#if os(iOS)
import ActivityKit

public struct SystemLiveActivityHost: LiveActivityHost {
    private typealias WorkoutActivity = Activity<WorkoutActivityAttributes>

    /// How long the result of a set stays on the Lock Screen.
    private static let resultDisplayTime: TimeInterval = 5 * 60
    /// After that the system dims the activity: the app has stopped updating it.
    private static let staleInterval: TimeInterval = 15 * 60

    public init() {}

    public func start(_ state: LiveWorkoutState) async throws {
        await endAll(nil, dismissalPolicy: .immediate)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        _ = try WorkoutActivity.request(
            attributes: WorkoutActivityAttributes(exercise: state.exercise), content: Self.content(state)
        )
    }

    public func update(_ state: LiveWorkoutState) async {
        for activity in WorkoutActivity.activities where activity.activityState != .ended {
            await activity.update(Self.content(state))
        }
    }

    public func end(_ state: LiveWorkoutState?) async {
        await endAll(
            state, dismissalPolicy: state == nil ? .immediate : .after(.now + Self.resultDisplayTime)
        )
    }

    private func endAll(_ state: LiveWorkoutState?, dismissalPolicy: ActivityUIDismissalPolicy) async {
        for activity in WorkoutActivity.activities {
            await activity.end(state.map(Self.content), dismissalPolicy: dismissalPolicy)
        }
    }

    private static func content(_ state: LiveWorkoutState) -> ActivityContent<LiveWorkoutState> {
        ActivityContent(state: state, staleDate: .now + staleInterval)
    }
}
#endif
