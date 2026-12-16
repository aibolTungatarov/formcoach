import ExerciseML
import FormEngine
import Foundation
import PoseKit
import Synchronization
import Testing
@testable import FeatureUI

/// Delivers the given frames and then waits, like a camera that keeps running.
private final class RecordedProvider: PoseProvider {
    let frames: AsyncStream<PoseFrame>
    let imageAspectRatio: Double? = DemoPoseProvider.aspectRatio
    private let recording: [PoseFrame]
    private let continuation: AsyncStream<PoseFrame>.Continuation
    private let error: PoseProviderError?
    private let stopped = Mutex(false)
    var isStopped: Bool { stopped.withLock { $0 } }

    init(_ recording: [PoseFrame] = [], error: PoseProviderError? = nil) {
        (frames, continuation) = AsyncStream.makeStream()
        self.recording = recording
        self.error = error
    }

    func start() async throws {
        if let error { throw error }
        for frame in recording { continuation.yield(frame) }
    }

    func stop() async { stopped.withLock { $0 = true } }
}

private struct FixedClassifier: ExerciseClassifier {
    let prediction: ExercisePrediction
    func classify(_ window: [PoseFrame], aspectRatio: Double) throws -> ExercisePrediction? { prediction }
}

@MainActor
@Suite("Exercise detection", .timeLimit(.minutes(1)))
struct ExerciseDetectionSessionTests {
    private func demo(_ exercise: Exercise, seconds: Double) -> [PoseFrame] {
        (0..<Int(seconds * 30)).map { DemoPoseProvider.frame(for: exercise, at: Double($0) / 30) }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(5)) }
    }

    /// The demo athlete is drawn by other code than the training data.
    @Test(arguments: Exercise.allCases)
    func bundledModelRecognizesTheDemoAthlete(_ exercise: Exercise) throws {
        var selector = ExerciseSelector(classifier: try CoreMLExerciseClassifier())
        var selected: Exercise?
        for frame in demo(exercise, seconds: 12) where selected == nil {
            selected = try selector.process(frame, aspectRatio: DemoPoseProvider.aspectRatio)
        }
        #expect(selected == exercise)
    }

    @Test(arguments: Exercise.allCases)
    func bundledModelIgnoresTheStartPose(_ exercise: Exercise) throws {
        var selector = ExerciseSelector(classifier: try CoreMLExerciseClassifier())
        let still = DemoPoseProvider.frame(for: exercise, at: 0)
        for index in 0..<240 {
            let frame = PoseFrame(timestamp: Double(index) / 30, joints: still.joints)
            #expect(try selector.process(frame, aspectRatio: DemoPoseProvider.aspectRatio) == nil)
        }
    }

    @Test func recognizedExerciseIsSelectedByItself() async throws {
        let provider = RecordedProvider(demo(.lunge, seconds: 15))
        let session = ExerciseDetectionSession(makeProvider: { provider })
        var selected: [Exercise] = []
        var wasStopped = false
        session.onSelect = { selected.append($0); wasStopped = provider.isStopped }
        session.start()
        try await waitUntil { !selected.isEmpty }
        #expect(selected == [.lunge])
        #expect(wasStopped, "the camera must be free before the workout starts")
        #expect(session.phase == .finished)
    }

    @Test func recognizedExerciseWaitsForConfirmation() async throws {
        // Recognized after 4 seconds; 6 seconds of frames end before the 3 seconds are over.
        let provider = RecordedProvider(demo(.squat, seconds: 6))
        let session = ExerciseDetectionSession(
            makeProvider: { provider },
            makeClassifier: { FixedClassifier(prediction: .init(label: .squat, confidence: 0.9)) }
        )
        var selected: [Exercise] = []
        session.onSelect = { selected.append($0) }
        session.start()
        try await waitUntil { session.phase == .recognized(.squat, secondsLeft: 1) || session.phase == .recognized(.squat, secondsLeft: 2) }
        #expect(selected.isEmpty)

        // The user knows better.
        session.select(.pushUp)
        try await waitUntil { !selected.isEmpty }
        #expect(selected == [.pushUp])
    }

    @Test func retryLooksAgain() async throws {
        let provider = RecordedProvider(demo(.squat, seconds: 5))
        let session = ExerciseDetectionSession(
            makeProvider: { provider },
            makeClassifier: { FixedClassifier(prediction: .init(label: .squat, confidence: 0.9)) }
        )
        session.start()
        try await waitUntil { if case .recognized = session.phase { true } else { false } }
        session.retry()
        #expect(session.phase == .watching)
        #expect(session.progress == 0)
        session.stop()
    }

    @Test func uncertainPredictionSelectsNothing() async throws {
        let last = demo(.squat, seconds: 12)
        let provider = RecordedProvider(last)
        let session = ExerciseDetectionSession(
            makeProvider: { provider },
            makeClassifier: { FixedClassifier(prediction: .init(label: .squat, confidence: 0.6)) }
        )
        session.start()
        try await waitUntil { session.frame?.timestamp == last.last?.timestamp }
        #expect(session.phase == .watching)
        #expect(session.isBodyVisible)
        session.stop()
    }

    @Test func exerciseCanBeChosenWithoutCamera() async throws {
        let session = ExerciseDetectionSession(makeProvider: { RecordedProvider(error: .cameraAccessDenied) })
        var selected: [Exercise] = []
        session.onSelect = { selected.append($0) }
        session.start()
        try await waitUntil { session.phase == .cameraDenied }
        session.select(.lunge)
        try await waitUntil { !selected.isEmpty }
        #expect(selected == [.lunge])
    }

    @Test func missingModelIsReported() async throws {
        let session = ExerciseDetectionSession(
            makeProvider: { RecordedProvider() },
            makeClassifier: { throw CoreMLExerciseClassifier.LoadingError.modelNotFound }
        )
        session.start()
        try await waitUntil { session.phase == .failed }
    }

    @Test func startingAWorkoutClosesTheDetection() {
        let router = WorkoutRouter()
        router.isDetectingExercise = true
        router.startWorkout(.lunge)
        #expect(!router.isDetectingExercise)
        #expect(router.path == [.lunge])
    }
}
