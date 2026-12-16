import ExerciseTraining
import FormEngine
import Foundation
import Testing
@testable import ExerciseML

/// The bundled model on generated athletes it was not trained on. These are regression checks of
/// the pipeline; they say nothing about real people.
@Suite("Bundled exercise model")
struct CoreMLExerciseClassifierTests {
    @Test func recognizesSyntheticAthletesNotUsedForTraining() throws {
        let classifier = try CoreMLExerciseClassifier()
        var matrix = ConfusionMatrix()
        for subject in 0..<12 {
            for recording in SyntheticDataset.recordings(.validation, subject: subject) {
                for window in recording.windows() {
                    let prediction = try #require(try classifier.classify(window))
                    #expect((0...1).contains(prediction.confidence))
                    matrix.add(actual: recording.label, predicted: prediction.label)
                }
            }
        }
        #expect(matrix.total > 800)
        #expect(try #require(matrix.accuracy) > 0.97)
        for label in ExerciseLabel.allCases {
            #expect(try #require(matrix.recall(label)) > 0.93, "\(label)")
        }
    }

    @Test func selectsNothingForUnseenMovements() throws {
        let classifier = try CoreMLExerciseClassifier()
        for subject in 0..<8 {
            for recording in SyntheticDataset.recordings(.unseenValidation, subject: subject) {
                var selector = ExerciseSelector(classifier: classifier)
                for frame in recording.frames {
                    #expect(try selector.process(frame, aspectRatio: recording.aspectRatio) == nil, "\(recording.detail)")
                }
            }
        }
    }

    @Test func saysNothingWithoutABody() throws {
        let frames = (0..<90).map { PoseFrame(timestamp: Double($0) / 30, joints: [:]) }
        #expect(try CoreMLExerciseClassifier().classify(frames, aspectRatio: 1) == nil)
    }
}

@Suite("Synthetic dataset")
struct SyntheticDatasetTests {
    @Test func sameSubjectIsGeneratedTheSameWay() throws {
        func encoded() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return try encoder.encode(SyntheticDataset.recordings(.training, subject: 3).map(\.frames[10].timestamp))
        }
        #expect(try encoded() == encoded())
        let a = SyntheticDataset.recordings(.training, subject: 3), b = SyntheticDataset.recordings(.training, subject: 3)
        #expect(a.map(\.frames) == b.map(\.frames))
    }

    @Test func splitsDoNotShareSubjects() {
        let splits = SyntheticDataset.Split.allCases
        let first = splits.map { SyntheticDataset.recordings($0, subject: 0)[0] }
        #expect(Set(first.map(\.subject)).count == splits.count)
        for (index, recording) in first.enumerated() {
            for other in first[(index + 1)...] { #expect(recording.frames != other.frames) }
        }
    }

    @Test func unseenMovementsAreNotInTraining() {
        let trained = Set((0..<40).flatMap { SyntheticDataset.recordings(.training, subject: $0) }.map(\.detail))
        for split in [SyntheticDataset.Split.unseenValidation, .unseenTest] {
            let unseen = SyntheticDataset.recordings(split, subject: 0)
            #expect(unseen.allSatisfy { $0.label == .other && !trained.contains($0.detail) })
        }
    }

    @Test func confusionMatrixCounts() throws {
        var matrix = ConfusionMatrix()
        for _ in 0..<3 { matrix.add(actual: .squat, predicted: .squat) }
        matrix.add(actual: .squat, predicted: .lunge)
        matrix.add(actual: .lunge, predicted: .lunge)
        #expect(matrix.accuracy == 0.8)
        #expect(matrix.recall(.squat) == 0.75)
        #expect(matrix.precision(.lunge) == 0.5)
        #expect(matrix.recall(.pushUp) == nil)
    }
}
