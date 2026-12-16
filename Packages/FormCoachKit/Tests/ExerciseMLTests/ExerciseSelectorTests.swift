import FormEngine
import Foundation
import Testing
@testable import ExerciseML

/// Answers with the given predictions in turn, then repeats the last one.
private final class ScriptedClassifier: ExerciseClassifier {
    private var answers: [ExercisePrediction?]
    private(set) var windows: [[PoseFrame]] = []

    init(_ answers: [ExercisePrediction?]) { self.answers = answers }

    func classify(_ window: [PoseFrame], aspectRatio: Double) throws -> ExercisePrediction? {
        windows.append(window)
        return answers.count > 1 ? answers.removeFirst() : answers[0]
    }
}

@Suite("Exercise selector")
struct ExerciseSelectorTests {
    private func certain(_ label: ExerciseLabel) -> ExercisePrediction { .init(label: label, confidence: 0.95) }

    /// Time of the selection and the exercise, at 30 frames per second.
    private func run(
        _ answers: [ExercisePrediction?], seconds: Double = 10, configuration: ExerciseSelector.Configuration = .init()
    ) throws -> (exercise: Exercise, time: TimeInterval)? {
        var selector = ExerciseSelector(classifier: ScriptedClassifier(answers), configuration: configuration)
        for index in 0..<Int(seconds * 30) {
            let time = Double(index) / 30
            if let exercise = try selector.process(PoseFrame(timestamp: time, joints: [:]), aspectRatio: 1) {
                return (exercise, time)
            }
        }
        return nil
    }

    @Test func selectsAfterSeveralCertainPredictions() throws {
        let result = try #require(try run([certain(.squat)]))
        #expect(result.exercise == .squat)
        // A full window, then two more predictions half a second apart.
        #expect((3.7...4.1).contains(result.time))
    }

    @Test func uncertainPredictionsSelectNothing() throws {
        #expect(try run([.init(label: .squat, confidence: 0.79)]) == nil)
    }

    @Test func otherMovementsSelectNothing() throws {
        #expect(try run([certain(.other)]) == nil)
        #expect(try run([nil]) == nil)
    }

    @Test func disagreementStartsTheCountOver() throws {
        let answers = [.squat, .squat, .lunge, .lunge, .other, .pushUp].map(certain)
        let result = try #require(try run(answers))
        #expect(result.exercise == .pushUp)
        #expect(result.time > 6)
    }

    @Test func windowHoldsOnlyRecentFrames() throws {
        let classifier = ScriptedClassifier([certain(.other)])
        var selector = ExerciseSelector(classifier: classifier)
        for index in 0..<300 {
            _ = try selector.process(PoseFrame(timestamp: Double(index) / 30, joints: [:]), aspectRatio: 1)
        }
        let window = try #require(classifier.windows.last)
        #expect(window.last!.timestamp - window.first!.timestamp <= PoseWindowFeatures.windowDuration)
        #expect(window.count > 80)
    }

    @Test func gapInThePictureStartsOver() throws {
        let classifier = ScriptedClassifier([certain(.squat)])
        var selector = ExerciseSelector(classifier: classifier)
        for index in 0..<100 {
            _ = try selector.process(PoseFrame(timestamp: Double(index) / 30, joints: [:]), aspectRatio: 1)
        }
        #expect(selector.progress > 0)
        _ = try selector.process(PoseFrame(timestamp: 20, joints: [:]), aspectRatio: 1)
        #expect(selector.progress == 0)
        #expect(selector.latest == nil)
    }
}
