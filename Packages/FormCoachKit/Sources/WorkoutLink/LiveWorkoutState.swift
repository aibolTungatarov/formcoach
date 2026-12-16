import FormEngine
import Foundation

/// What the Live Activity and the watch show about the set in progress.
public struct LiveWorkoutState: Codable, Hashable, Sendable {
    public enum Phase: Codable, Hashable, Sendable {
        /// The athlete is getting into the frame; nothing is counted yet.
        case preparing
        case active
        case paused
        case resting(until: Date)
        /// The set is saved; `score` is 0...100.
        case finished(score: Int)
    }

    public var exercise: Exercise
    /// 1-based position of the set within the workout.
    public var setNumber: Int
    public var reps: Int
    public var phase: Phase
    /// Active seconds at `measuredAt`, without pauses.
    public var elapsed: TimeInterval
    public var measuredAt: Date

    public init(
        exercise: Exercise, setNumber: Int, reps: Int, phase: Phase, elapsed: TimeInterval, measuredAt: Date = .now
    ) {
        self.exercise = exercise
        self.setNumber = setNumber
        self.reps = reps
        self.phase = phase
        self.elapsed = elapsed
        self.measuredAt = measuredAt
    }

    /// The moment a running timer has to count from, so that the system can tick without updates.
    /// `nil` while the time stands still.
    public var timerStart: Date? {
        phase == .active ? measuredAt.addingTimeInterval(-elapsed) : nil
    }

    /// `true` when only the clock differs, which a running timer shows by itself.
    public func hasSameContent(as other: LiveWorkoutState) -> Bool {
        exercise == other.exercise && setNumber == other.setNumber && reps == other.reps && phase == other.phase
    }
}

#if os(iOS)
import ActivityKit

public struct WorkoutActivityAttributes: ActivityAttributes {
    public typealias ContentState = LiveWorkoutState

    public var exercise: Exercise

    public init(exercise: Exercise) {
        self.exercise = exercise
    }
}
#endif
