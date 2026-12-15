import Foundation

/// The One Euro filter (Casiez et al., 2012): an adaptive low-pass filter that smooths
/// jitter at low speeds and reduces lag at high speeds.
public struct OneEuroFilter: Sendable {
    /// Tuning parameters.
    public struct Parameters: Sendable, Equatable {
        /// Minimum cutoff frequency in Hz. Lower = smoother when still, but more lag.
        public var minCutoff: Double
        /// Speed coefficient. Higher = less lag during fast motion.
        public var beta: Double
        /// Cutoff frequency in Hz for the derivative estimate.
        public var dCutoff: Double

        /// - Parameters:
        ///   - minCutoff: Default 1.0 Hz.
        ///   - beta: Default 0.007 (value of the original paper for pixel units).
        ///   - dCutoff: Default 1.0 Hz.
        public init(minCutoff: Double = 1.0, beta: Double = 0.007, dCutoff: Double = 1.0) {
            self.minCutoff = minCutoff
            self.beta = beta
            self.dCutoff = dCutoff
        }

        /// Defaults tuned for normalized (0...1) joint coordinates at 30-60 fps.
        public static let pose = Parameters(minCutoff: 1.0, beta: 4.0, dCutoff: 1.0)
    }

    public var parameters: Parameters

    /// Last filtered value, or `nil` before the first sample.
    public private(set) var lastValue: Double?
    /// Timestamp of the last accepted sample.
    public private(set) var lastTimestamp: TimeInterval?
    private var lastDerivative: Double = 0

    public init(parameters: Parameters = Parameters()) {
        self.parameters = parameters
    }

    public init(minCutoff: Double, beta: Double, dCutoff: Double = 1.0) {
        self.parameters = Parameters(minCutoff: minCutoff, beta: beta, dCutoff: dCutoff)
    }

    /// Filters `value` sampled at `timestamp` (seconds) and returns the smoothed value.
    ///
    /// The first sample is returned unchanged. A sample whose timestamp does not advance
    /// is ignored and the previous output is returned.
    public mutating func filter(_ value: Double, timestamp: TimeInterval) -> Double {
        guard let previous = lastValue, let previousTime = lastTimestamp else {
            lastValue = value
            lastTimestamp = timestamp
            lastDerivative = 0
            return value
        }
        let dt = timestamp - previousTime
        guard dt > 0 else { return previous }

        let rawDerivative = (value - previous) / dt
        let derivative = Self.lowPass(
            rawDerivative, previous: lastDerivative,
            alpha: Self.alpha(cutoff: parameters.dCutoff, dt: dt)
        )
        let cutoff = parameters.minCutoff + parameters.beta * abs(derivative)
        let filtered = Self.lowPass(value, previous: previous, alpha: Self.alpha(cutoff: cutoff, dt: dt))

        lastValue = filtered
        lastDerivative = derivative
        lastTimestamp = timestamp
        return filtered
    }

    /// Forgets all history; the next sample passes through unchanged.
    public mutating func reset() {
        lastValue = nil
        lastTimestamp = nil
        lastDerivative = 0
    }

    static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * Double.pi * max(cutoff, 1e-6))
        return 1 / (1 + tau / dt)
    }

    static func lowPass(_ value: Double, previous: Double, alpha: Double) -> Double {
        alpha * value + (1 - alpha) * previous
    }
}

/// Smooths whole `PoseFrame`s with one `OneEuroFilter` per joint coordinate.
public struct PoseSmoother: Sendable {
    private struct JointFilters: Sendable {
        var x: OneEuroFilter
        var y: OneEuroFilter
        var lastSeen: TimeInterval
    }

    public var parameters: OneEuroFilter.Parameters
    /// A joint unseen for longer than this (seconds) restarts its filters instead of
    /// gliding from a stale position.
    public var resetAfterGap: TimeInterval

    private var filters: [Joint: JointFilters] = [:]

    public init(parameters: OneEuroFilter.Parameters = .pose, resetAfterGap: TimeInterval = 0.5) {
        self.parameters = parameters
        self.resetAfterGap = resetAfterGap
    }

    /// Returns `frame` with every joint location smoothed. Confidences pass through.
    public mutating func smooth(_ frame: PoseFrame) -> PoseFrame {
        var output = frame
        let t = frame.timestamp
        for (joint, point) in frame.joints {
            var state: JointFilters
            if let existing = filters[joint], t - existing.lastSeen <= resetAfterGap {
                state = existing
            } else {
                state = JointFilters(
                    x: OneEuroFilter(parameters: parameters),
                    y: OneEuroFilter(parameters: parameters),
                    lastSeen: t
                )
            }
            let x = state.x.filter(point.location.x, timestamp: t)
            let y = state.y.filter(point.location.y, timestamp: t)
            state.lastSeen = t
            filters[joint] = state
            output.joints[joint] = JointPoint(location: Point2D(x: x, y: y), confidence: point.confidence)
        }
        return output
    }

    /// Forgets all joint history.
    public mutating func reset() {
        filters.removeAll()
    }
}
