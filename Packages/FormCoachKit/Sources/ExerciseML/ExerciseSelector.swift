import FormEngine
import Foundation

/// Watches the live poses and decides when the exercise is certain enough to be selected.
///
/// A single window can be wrong, so several in a row have to agree with high confidence.
/// Time comes only from frame timestamps, so the behavior is reproducible in tests.
public struct ExerciseSelector {
    public struct Configuration: Sendable {
        /// Predictions below this confidence don't count.
        public var confidenceThreshold = 0.8
        /// This many predictions in a row must name the same exercise.
        public var requiredAgreement = 3
        /// Seconds between predictions.
        public var interval: TimeInterval = 0.5
        /// A longer gap between frames starts the observation over.
        public var maximumFrameGap: TimeInterval = 1

        public init() {}
    }

    public let configuration: Configuration
    /// The latest prediction, also if it is not certain. `nil` until there is one, or when the
    /// body is not visible.
    public private(set) var latest: ExercisePrediction?
    /// How close the selection is, 0...1.
    public var progress: Double { min(1, Double(agreement) / Double(configuration.requiredAgreement)) }

    private let classifier: any ExerciseClassifier
    private var window: [PoseFrame] = []
    private var nextPredictionAt: TimeInterval?
    private var candidate: Exercise?
    private var agreement = 0

    public init(classifier: any ExerciseClassifier, configuration: Configuration = .init()) {
        self.classifier = classifier
        self.configuration = configuration
    }

    /// Adds a frame. Returns the exercise once it is recognized with enough confidence.
    public mutating func process(_ frame: PoseFrame, aspectRatio: Double) throws -> Exercise? {
        if let last = window.last {
            let gap = frame.timestamp - last.timestamp
            if gap < 0 || gap > configuration.maximumFrameGap { reset() }
        }
        window.append(frame)
        let start = frame.timestamp - PoseWindowFeatures.windowDuration
        window.removeAll { $0.timestamp < start }

        let due = nextPredictionAt ?? (window[0].timestamp + PoseWindowFeatures.windowDuration * 0.95)
        guard frame.timestamp >= due else {
            nextPredictionAt = due
            return nil
        }
        nextPredictionAt = frame.timestamp + configuration.interval

        latest = try classifier.classify(window, aspectRatio: aspectRatio)
        guard let latest, let exercise = latest.label.exercise, latest.confidence >= configuration.confidenceThreshold else {
            candidate = nil
            agreement = 0
            return nil
        }
        agreement = exercise == candidate ? agreement + 1 : 1
        candidate = exercise
        return agreement >= configuration.requiredAgreement ? exercise : nil
    }

    /// Forgets everything seen so far.
    public mutating func reset() {
        window = []
        latest = nil
        nextPredictionAt = nil
        candidate = nil
        agreement = 0
    }
}
