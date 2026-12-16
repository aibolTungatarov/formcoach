import Foundation
import WorkoutLink

/// Shows the set in progress outside the app: on the Lock Screen, on the watch.
@MainActor
public protocol WorkoutStateSink: AnyObject {
    /// `nil` when the workout screen was left without a result.
    func update(_ state: LiveWorkoutState?)
}

/// Passes each change of the workout to all sinks once.
@MainActor
public final class WorkoutBroadcaster {
    public private(set) var state: LiveWorkoutState?
    private let sinks: [any WorkoutStateSink]

    public init(sinks: [any WorkoutStateSink]) {
        self.sinks = sinks
    }

    public func send(_ newState: LiveWorkoutState?) {
        if let state, let newState, state.hasSameContent(as: newState) { return }
        if state == nil, newState == nil { return }
        state = newState
        for sink in sinks { sink.update(newState) }
    }
}
