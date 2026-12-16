import FormEngine
import Foundation

/// What the classifier can answer: one of the supported exercises, or anything else.
public enum ExerciseLabel: String, CaseIterable, Sendable, Codable {
    case squat, pushUp, lunge
    /// Standing, walking, stretching, another exercise...
    case other

    public init(_ exercise: Exercise) {
        switch exercise {
        case .squat: self = .squat
        case .pushUp: self = .pushUp
        case .lunge: self = .lunge
        }
    }

    /// `nil` for `other`.
    public var exercise: Exercise? {
        switch self {
        case .squat: .squat
        case .pushUp: .pushUp
        case .lunge: .lunge
        case .other: nil
        }
    }
}

public struct ExercisePrediction: Equatable, Sendable {
    public var label: ExerciseLabel
    /// The model's probability of `label`, 0...1. It is calibrated on synthetic data only.
    public var confidence: Double

    public init(label: ExerciseLabel, confidence: Double) {
        self.label = label
        self.confidence = confidence
    }
}

/// Recognizes the exercise in a short sequence of poses.
///
/// Not `Sendable`: a Core ML model must be used from one thread at a time.
public protocol ExerciseClassifier {
    /// - Parameters:
    ///   - window: Consecutive frames, about `PoseWindowFeatures.windowDuration` long.
    ///   - aspectRatio: Width / height of the image the poses were found in.
    /// - Returns: `nil` if the body is not visible well enough to tell.
    func classify(_ window: [PoseFrame], aspectRatio: Double) throws -> ExercisePrediction?
}
