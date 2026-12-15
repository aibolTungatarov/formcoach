import Foundation

/// Phase of a single repetition. "Top" is the high-metric end (e.g. legs straight).
public enum RepPhase: String, Sendable, Codable, CaseIterable {
    /// Waiting for the athlete to reach the starting (top) position.
    case idle
    case top
    case descending
    case bottom
    case ascending
}

/// Summary of a completed repetition.
public struct RepSummary: Equatable, Sendable, Codable {
    /// 1-based index of the rep within the set.
    public var index: Int
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    /// Lowest metric value reached during the rep (depth, e.g. minimum knee angle).
    public var minMetric: Double

    public init(index: Int, startTime: TimeInterval, endTime: TimeInterval, minMetric: Double) {
        self.index = index
        self.startTime = startTime
        self.endTime = endTime
        self.minMetric = minMetric
    }

    /// Rep duration in seconds.
    public var duration: TimeInterval { endTime - startTime }
}

/// Events emitted by `RepCounter`.
public enum RepEvent: Equatable, Sendable {
    /// The metric left the top zone; `index` is the number the rep will get if completed.
    case repStarted(index: Int)
    /// The metric crossed `bottomThreshold` (emitted once per rep).
    case reachedBottom(metric: Double)
    /// The rep finished at the top and passed validation.
    case repCompleted(RepSummary)
    /// The rep was abandoned (returned to top without reaching bottom) or was too fast.
    case repDiscarded(minMetric: Double)
}

/// State machine that counts reps from a scalar metric that is high at the top
/// of the movement and low at the bottom (e.g. knee or elbow angle in degrees).
///
/// `top -> descending -> bottom -> ascending -> top` counts one rep. Hysteresis prevents
/// jitter around thresholds from toggling phases, and reps shorter than `minRepDuration`
/// are discarded.
public struct RepCounter: Sendable {
    public struct Configuration: Sendable, Equatable {
        /// Metric at or above this is the top position. Must be greater than `bottomThreshold`.
        public var topThreshold: Double
        /// Metric at or below this counts as reaching the bottom.
        public var bottomThreshold: Double
        /// Dead band: a rep starts below `topThreshold - hysteresis` and the ascent starts
        /// above `bottomThreshold + hysteresis`.
        public var hysteresis: Double
        /// Reps faster than this (seconds) are rejected as noise.
        public var minRepDuration: TimeInterval

        public init(
            topThreshold: Double = 160,
            bottomThreshold: Double = 100,
            hysteresis: Double = 5,
            minRepDuration: TimeInterval = 0.5
        ) {
            self.topThreshold = topThreshold
            self.bottomThreshold = bottomThreshold
            self.hysteresis = hysteresis
            self.minRepDuration = minRepDuration
        }
    }

    public var configuration: Configuration
    public private(set) var phase: RepPhase = .idle
    /// Number of completed reps.
    public private(set) var repCount: Int = 0
    /// Minimum metric of the rep in progress, if any.
    public private(set) var currentMinMetric: Double?

    private var repStartTime: TimeInterval?
    private var reachedBottomThisRep = false

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    /// `true` while a rep is in progress (descending, bottom or ascending).
    public var isInRep: Bool {
        phase == .descending || phase == .bottom || phase == .ascending
    }

    /// Feeds one metric sample and returns the events it triggered (possibly none).
    public mutating func update(metric: Double, timestamp: TimeInterval) -> [RepEvent] {
        guard metric.isFinite else { return [] }
        let c = configuration
        var events: [RepEvent] = []

        if phase == .idle {
            guard metric >= c.topThreshold else { return events }
            phase = .top
        }

        if phase == .top, metric < c.topThreshold - c.hysteresis {
            phase = .descending
            repStartTime = timestamp
            currentMinMetric = metric
            reachedBottomThisRep = false
            events.append(.repStarted(index: repCount + 1))
        }

        if isInRep {
            currentMinMetric = min(currentMinMetric ?? metric, metric)
        }

        if phase == .descending {
            if metric <= c.bottomThreshold {
                phase = .bottom
                if !reachedBottomThisRep {
                    reachedBottomThisRep = true
                    events.append(.reachedBottom(metric: metric))
                }
            } else if metric >= c.topThreshold {
                events.append(.repDiscarded(minMetric: currentMinMetric ?? metric))
                endRep()
            }
        }

        if phase == .bottom, metric > c.bottomThreshold + c.hysteresis {
            phase = .ascending
        }

        if phase == .ascending {
            if metric <= c.bottomThreshold {
                phase = .bottom
            } else if metric >= c.topThreshold {
                let start = repStartTime ?? timestamp
                let minMetric = currentMinMetric ?? metric
                if timestamp - start >= c.minRepDuration {
                    repCount += 1
                    events.append(.repCompleted(RepSummary(
                        index: repCount, startTime: start, endTime: timestamp, minMetric: minMetric
                    )))
                } else {
                    events.append(.repDiscarded(minMetric: minMetric))
                }
                endRep()
            }
        }

        return events
    }

    /// Resets to `idle` with zero reps.
    public mutating func reset() {
        phase = .idle
        repCount = 0
        currentMinMetric = nil
        repStartTime = nil
        reachedBottomThisRep = false
    }

    private mutating func endRep() {
        phase = .top
        currentMinMetric = nil
        repStartTime = nil
        reachedBottomThisRep = false
    }
}
