import Foundation

/// Picks what the coach says during a set, so that the athlete hears a few useful cues and not
/// a stream of them.
///
/// - The most serious issue wins; at most one issue is spoken per `cooldown`.
/// - An issue that arrives during the cooldown waits for it to end, but not longer than `maxDelay`:
///   a late cue would be about a movement that is already over.
/// - An issue already spoken in this set is repeated only if it persists for
///   `repsBeforeRepeat` more reps in a row.
/// - The rep count is spoken only when there is nothing more important to say.
///
/// Time is passed in, in seconds of the set.
public struct CueScheduler: Sendable {
    public enum Cue: Equatable, Sendable {
        case issue(FormIssue)
        case repCount(Int)
    }

    public struct Configuration: Sendable {
        public var cooldown: TimeInterval = 3
        public var maxDelay: TimeInterval = 1.5
        public var repsBeforeRepeat = 2
        /// `bodyNotVisible` doesn't belong to a rep, so its repetition is limited by time.
        public var notVisibleInterval: TimeInterval = 10
        /// The rep count is skipped this soon after an issue, which is probably still being spoken.
        public var countPauseAfterIssue: TimeInterval = 1.5
        public var countsReps = true

        public init() {}
    }

    public var configuration: Configuration

    private var lastIssueAt: TimeInterval?
    private var lastSpoken: [FormIssue: TimeInterval] = [:]
    /// Reps in a row with the issue since it was last spoken.
    private var persistence: [FormIssue: Int] = [:]
    private var waiting: (issue: FormIssue, since: TimeInterval)?

    public init(configuration: Configuration = .init()) {
        self.configuration = configuration
    }

    /// Starts a new set.
    public mutating func reset() {
        self = CueScheduler(configuration: configuration)
    }

    /// Forgets a cue that has not been spoken yet, for example when the set is paused.
    public mutating func dropWaiting() {
        waiting = nil
    }

    /// Call for every frame, also without events: a waiting cue may be due.
    public mutating func update(_ events: [FormEvent], at time: TimeInterval) -> Cue? {
        var completedRep: Int?
        for event in events {
            switch event {
            case .issue(let issue): register(issue, at: time)
            case .repCompleted(let rep):
                completedRep = rep.summary.index
                for issue in persistence.keys where !rep.issues.contains(issue) { persistence[issue] = 0 }
            case .repStarted, .reachedBottom: break
            }
        }

        if let issue = dueIssue(at: time) {
            lastIssueAt = time
            lastSpoken[issue] = time
            persistence[issue] = 0
            return .issue(issue)
        }
        guard configuration.countsReps, let completedRep else { return nil }
        // Speaking the number now would delay or cut off the issue.
        if waiting != nil { return nil }
        if let lastIssueAt, time - lastIssueAt < configuration.countPauseAfterIssue { return nil }
        return .repCount(completedRep)
    }

    private mutating func register(_ issue: FormIssue, at time: TimeInterval) {
        if let spokenAt = lastSpoken[issue] {
            if issue == .bodyNotVisible {
                guard time - spokenAt >= configuration.notVisibleInterval else { return }
            } else {
                persistence[issue, default: 0] += 1
                guard persistence[issue]! >= configuration.repsBeforeRepeat else { return }
            }
        }
        // Of two equally serious issues, the fresh one is more relevant.
        if let waiting, time - waiting.since <= configuration.maxDelay, waiting.issue.severity > issue.severity { return }
        waiting = (issue, time)
    }

    private mutating func dueIssue(at time: TimeInterval) -> FormIssue? {
        guard let next = waiting else { return nil }
        guard time - next.since <= configuration.maxDelay else {
            waiting = nil
            return nil
        }
        if let lastIssueAt, time - lastIssueAt < configuration.cooldown { return nil }
        waiting = nil
        return next.issue
    }
}
