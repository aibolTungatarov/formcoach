import ExerciseML
import FormEngine
import Foundation

/// Generated athletes doing the exercises and other things.
///
/// None of this is a recording of a person: it shows that the pipeline works and gives the model
/// something to start from, and says nothing about the accuracy on real people.
public enum SyntheticDataset {
    /// Every split has its own subjects, so body proportions, style, tempo and camera of the test
    /// recordings never occur in training.
    public enum Split: String, CaseIterable, Sendable {
        case training
        /// For choosing features and settings.
        case validation, hardValidation, unseenValidation
        /// For the reported numbers; not looked at while the model is being changed.
        case test
        /// Filmed from worse angles with more detector errors than the app asks for.
        case hardTest
        /// Only kinds of movement that never occur in training. The answer must be `other`.
        case unseenTest

        public var defaultSubjects: Int {
            switch self {
            case .training: 600
            case .validation, .hardValidation, .unseenValidation: 100
            case .test, .hardTest, .unseenTest: 200
            }
        }

        fileprivate var seed: UInt64 {
            switch self {
            case .training: 1_000_000
            case .validation: 2_000_000
            case .hardValidation: 3_000_000
            case .unseenValidation: 4_000_000
            case .test: 5_000_000
            case .hardTest: 6_000_000
            case .unseenTest: 7_000_000
            }
        }

        /// Kinds of `other` movement in this split. The unseen ones differ between validation and test.
        fileprivate var otherKinds: [String] {
            switch self {
            case .unseenValidation: ["mountainClimbers", "kneeling", "boxing"]
            case .unseenTest: ["gluteBridge", "jumpRope", "sideLunge", "seatedTwist"]
            default: SyntheticMovement.otherKinds
            }
        }
    }

    /// Two recordings of each exercise and up to six of other movements per subject.
    public static func recordings(_ split: Split, subject index: Int) -> [PoseRecording] {
        // The subjects' streams must not overlap, so the index goes through the generator first.
        var seeds = SeededGenerator(seed: split.seed + UInt64(index))
        var random = SeededGenerator(seed: seeds.next())
        let shape = BodyShape(using: &random)
        let others = split.otherKinds.shuffled(using: &random).prefix(6).map { (ExerciseLabel.other, Optional($0)) }
        let isUnseen = split == .unseenValidation || split == .unseenTest
        let exercises: [(ExerciseLabel, String?)] = isUnseen
            ? [] : [.squat, .pushUp, .lunge].flatMap { [($0, nil), ($0, nil)] }
        return (exercises + others).map { label, kind in
            let isHard = switch split {
            case .training: random.chance(0.4)
            case .hardValidation, .hardTest: true
            default: false
            }
            return recording(
                label, kind: kind, shape: shape, subject: "\(split.rawValue)-\(index)",
                difficulty: isHard ? .hard : .normal, using: &random
            )
        }
    }

    private static func recording(
        _ label: ExerciseLabel, kind: String?, shape: BodyShape, subject: String,
        difficulty: SyntheticCamera.Difficulty, using random: inout SeededGenerator
    ) -> PoseRecording {
        let duration = 8.0
        let movement = SyntheticMovement.make(label, shape: shape, kind: kind, using: &random)
        let samples = stride(from: 0, through: duration, by: 0.25).map { movement.posture($0).joints(of: shape) }
        let camera = SyntheticCamera(filming: samples, difficulty: difficulty, using: &random)
        let frames = (0..<Int(duration * camera.framesPerSecond)).map { index in
            let time = Double(index) / camera.framesPerSecond
            return camera.frame(of: movement.posture(time).joints(of: shape), at: time, using: &random)
        }
        return PoseRecording(
            label: label, subject: subject, detail: movement.name, isSynthetic: true,
            aspectRatio: camera.aspectRatio, frames: frames
        )
    }
}
