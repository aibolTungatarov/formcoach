import Foundation

/// A button pressed on the watch, as a WatchConnectivity dictionary.
///
/// Sent only while the phone is reachable and never stored: a late command would surprise the user.
public enum WatchCommand: String, Sendable, CaseIterable {
    /// Skips the start pose, or ends the rest and goes to the next set.
    case start
    case pause, resume
    case finish

    private static let key = "command"

    public init?(dictionary: [String: Any]) {
        guard let value = dictionary[Self.key] as? String else { return nil }
        self.init(rawValue: value)
    }

    public var dictionary: [String: Any] { [Self.key: rawValue] }
}

extension LiveWorkoutState {
    /// The buttons that make sense now. A set without reps has no result, so it can't be finished.
    public var commands: [WatchCommand] {
        switch phase {
        case .preparing, .resting, .finished: [.start]
        case .active: reps > 0 ? [.pause, .finish] : [.pause]
        case .paused: reps > 0 ? [.resume, .finish] : [.resume]
        }
    }
}
