import FormEngine
import Foundation
import PoseKit
import Testing
@testable import FeatureUI

private final class FakeSpeaker: CueSpeaking, @unchecked Sendable {
    // Only used on the main actor.
    var phrases: [String] = []
    var stops = 0
    func say(_ text: String, urgent: Bool) { phrases.append(text) }
    func stop() { stops += 1 }
}

@MainActor
private final class FakeHaptics: HapticPlaying {
    var played: [WorkoutHaptic] = []
    func play(_ haptic: WorkoutHaptic) { played.append(haptic) }
}

/// Delivers prepared frames, then waits to be stopped.
private final class ScriptedProvider: PoseProvider {
    let frames: AsyncStream<PoseFrame>
    let imageAspectRatio: Double? = DemoPoseProvider.aspectRatio
    private let continuation: AsyncStream<PoseFrame>.Continuation

    init(_ script: [PoseFrame]) {
        (frames, continuation) = AsyncStream.makeStream()
        script.forEach { continuation.yield($0) }
    }

    func start() async throws {}
    func stop() async { continuation.finish() }
}

@MainActor
@Suite("Workout feedback", .timeLimit(.minutes(1)))
struct WorkoutFeedbackTests {
    private let speaker = FakeSpeaker()
    private let haptics = FakeHaptics()

    private func makeFeedback(_ settings: FeedbackSettings = .init()) -> WorkoutFeedback {
        WorkoutFeedback(speaker: speaker, haptics: haptics, settings: { settings })
    }

    private func rep(_ index: Int, _ issues: FormIssue...) -> FormEvent {
        .repCompleted(FormEngine.RepResult(
            summary: RepSummary(index: index, startTime: 0, endTime: 1, minMetric: 90), issues: issues
        ))
    }

    /// The demo as the app plays it: the start pose first, then reps.
    private func demo(_ exercise: Exercise, seconds: Double) -> [PoseFrame] {
        (0..<Int(seconds * 30)).map { index in
            let time = Double(index) / 30
            var frame = DemoPoseProvider.frame(for: exercise, at: max(0, time - DemoPoseProvider.startPoseDuration))
            frame.timestamp = time
            return frame
        }
    }

    @Test("Countdown, count and cues are spoken; every rep is felt")
    func speaksAndVibrates() {
        let feedback = makeFeedback()
        feedback.handle([.countdown(3), .countdown(2), .countdown(1), .started], exercise: .squat)
        feedback.handle([rep(1)], at: 3)
        feedback.handle([.issue(.kneesCaveIn)], at: 5)
        feedback.handle([rep(2, .kneesCaveIn)], at: 9)
        #expect(speaker.phrases == ["три", "два", "один", "Начали", "один", "Колени наружу", "два"])
        #expect(haptics.played == [.setStarted, .repCompleted, .criticalIssue, .repCompleted])
    }

    @Test("Voice, counting and vibration are turned off separately")
    func followsSettings() {
        var settings = FeedbackSettings()
        settings.speaks = false
        makeFeedback(settings).handle([rep(1)], at: 1)
        #expect(speaker.phrases.isEmpty)
        #expect(haptics.played == [.repCompleted])

        settings = FeedbackSettings()
        settings.countsReps = false
        settings.vibrates = false
        let feedback = makeFeedback(settings)
        feedback.handle([rep(1)], at: 1)
        feedback.handle([.issue(.insufficientDepth)], at: 2)
        #expect(speaker.phrases == ["Глубже"])
        #expect(haptics.played == [.repCompleted])
    }

    @Test("Settings are read from UserDefaults; everything is on by default")
    func storedSettings() throws {
        let name = "WorkoutFeedbackTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(FeedbackSettings(defaults: defaults) == FeedbackSettings())
        defaults.set(false, forKey: AppStorageKeys.voiceCues)
        defaults.set(90.0, forKey: AppStorageKeys.restDuration)
        let stored = FeedbackSettings(defaults: defaults)
        #expect(!stored.speaks)
        #expect(stored.countsReps)
        #expect(stored.restDuration == 90)
    }

    @Test("The demo athlete starts the set on its own and gets cues", arguments: Exercise.allCases)
    func demoSet(_ exercise: Exercise) async throws {
        let script = demo(exercise, seconds: 14)
        let session = LiveWorkoutSession(
            exercise: exercise, makeProvider: { _ in ScriptedProvider(script) }, waitsForStartPose: true
        )
        let feedback = makeFeedback()
        feedback.follow(session)
        session.start()
        while session.frame?.timestamp != script.last?.timestamp { try await Task.sleep(for: .milliseconds(2)) }
        #expect(session.phase == .running)
        #expect(session.repCount == 3)
        // The countdown is not exercise time.
        #expect(abs(session.elapsed - (14 - 3.5)) < 0.2)
        #expect(speaker.phrases.starts(with: ["три", "два", "один", "Начали", "один"]))
        // The second demo rep is bad on purpose.
        #expect(speaker.phrases.dropFirst(5).contains { phrase in FormIssue.allCases.contains { $0.cue == phrase } })
        session.pause()
        #expect(speaker.stops == 1)
        session.stop()
    }

    @Test("The set can be started without the countdown, and sets are numbered")
    func startNow() async throws {
        let nobody = (0..<10).map { PoseFrame(timestamp: Double($0) / 30, joints: [:]) }
        let reps = demo(.squat, seconds: 12)
        var scripts = [nobody, reps, nobody]
        let session = LiveWorkoutSession(
            exercise: .squat, makeProvider: { _ in ScriptedProvider(scripts.removeFirst()) }, waitsForStartPose: true
        )
        func play(until timestamp: TimeInterval?) async throws {
            session.start()
            while session.frame?.timestamp != timestamp { try await Task.sleep(for: .milliseconds(2)) }
        }
        try await play(until: nobody.last?.timestamp)
        #expect(session.phase == .positioning)
        #expect(session.startedAt == nil)
        session.startCounting()
        #expect(session.phase == .running)
        #expect(session.startedAt != nil)
        session.stop()

        // The first set had no reps, so its number is used again.
        try await play(until: reps.last?.timestamp)
        #expect(session.setNumber == 1)
        #expect(session.repCount > 0)
        session.stop()
        try await play(until: nobody.last?.timestamp)
        #expect(session.setNumber == 2)
        session.stop()
    }

    // MARK: - Rest

    @Test("The rest timer counts down by dates")
    func restTimer() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        var timer = RestTimer(startedAt: start, duration: 60)
        #expect(timer.secondsLeft(at: start) == 60)
        #expect(timer.secondsLeft(at: start + 59.5) == 1)
        #expect(!timer.isOver(at: start + 59.5))
        #expect(timer.isOver(at: start + 60))
        #expect(timer.progress(at: start + 30) == 0.5)
        timer.extend(by: 30, at: start + 30)
        #expect(timer.secondsLeft(at: start + 30) == 60)
        // After the end, the extra time is counted from now.
        timer.extend(by: 30, at: start + 200)
        #expect(timer.secondsLeft(at: start + 200) == 30)
        #expect(timer.progress(at: start + 200) == 0)
    }

    @Test("The end of the rest announces the next set")
    func restOver() {
        makeFeedback().restIsOver(nextSet: 2)
        #expect(speaker.phrases == ["Отдых окончен. Подход два"])
        #expect(haptics.played == [.restOver])
    }
}
