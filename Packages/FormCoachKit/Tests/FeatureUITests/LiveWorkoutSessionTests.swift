import FormEngine
import Foundation
import PoseKit
import Synchronization
import Testing
@testable import FeatureUI

/// A provider that delivers exactly the frames the test sends.
private final class FakeProvider: PoseProvider {
    let frames: AsyncStream<PoseFrame>
    let imageAspectRatio: Double?
    private let continuation: AsyncStream<PoseFrame>.Continuation
    private let startError: PoseProviderError?
    private let calls = Mutex((starts: 0, stops: 0))

    var starts: Int { calls.withLock { $0.starts } }
    var stops: Int { calls.withLock { $0.stops } }

    init(aspectRatio: Double? = nil, startError: PoseProviderError? = nil) {
        (frames, continuation) = AsyncStream.makeStream()
        imageAspectRatio = aspectRatio
        self.startError = startError
    }

    func start() async throws {
        calls.withLock { $0.starts += 1 }
        if let startError { throw startError }
    }

    func stop() async {
        calls.withLock { $0.stops += 1 }
    }

    func send(_ frames: [PoseFrame]) {
        for frame in frames { continuation.yield(frame) }
    }

    func finish() { continuation.finish() }
}

@MainActor
@Suite("Live workout session", .timeLimit(.minutes(1)))
struct LiveWorkoutSessionTests {
    /// Demo poses between two times, at 30 fps. Rep number `n` ends at `n * 2.6` seconds.
    private func demoFrames(
        _ exercise: Exercise, reps: ClosedRange<Int>, timeShift: TimeInterval = 0
    ) -> [PoseFrame] {
        let first = Int(Double(reps.lowerBound - 1) * DemoPoseProvider.repDuration * 30)
        let last = Int(Double(reps.upperBound) * DemoPoseProvider.repDuration * 30)
        return (first..<last).map { index in
            var frame = DemoPoseProvider.frame(for: exercise, at: Double(index) / 30)
            frame.timestamp += timeShift
            return frame
        }
    }

    private func makeSession(_ exercise: Exercise = .squat, _ provider: FakeProvider) -> LiveWorkoutSession {
        LiveWorkoutSession(exercise: exercise, makeProvider: { _ in provider })
    }

    private func wait(until condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(2)) }
    }

    /// Sends frames and waits until the session has processed the last one.
    private func play(_ frames: [PoseFrame], _ provider: FakeProvider, _ session: LiveWorkoutSession) async throws {
        provider.send(frames)
        let last = try #require(frames.last)
        try await wait { session.frame?.timestamp == last.timestamp }
    }

    // MARK: - Analysis

    @Test("Every exercise runs through its own analyzer", arguments: [
        (Exercise.squat, FormIssue.insufficientDepth),
        (.pushUp, .hipsSagging),
        (.lunge, .torsoTooFarForward),
    ])
    func countsReps(_ exercise: Exercise, _ expectedIssue: FormIssue) async throws {
        let provider = FakeProvider(aspectRatio: DemoPoseProvider.aspectRatio)
        let session = makeSession(exercise, provider)
        session.start()
        // One more rep is in progress at the end, so that the third one is surely complete.
        try await play(demoFrames(exercise, reps: 1...4), provider, session)
        #expect(session.completedReps.count >= 3)
        #expect(session.completedReps.prefix(3).map(\.summary.index) == [1, 2, 3])
        #expect(session.completedReps.prefix(3).map(\.issues) == [[], [expectedIssue], []])
        #expect(session.imageAspectRatio == DemoPoseProvider.aspectRatio)
        #expect(abs(session.elapsed - (4 * 2.6 - 1.0 / 30)) < 0.05)
        session.stop()
    }

    @Test("Analyzer events are forwarded in non-empty batches and match completedReps")
    func forwardsEvents() async throws {
        let provider = FakeProvider(aspectRatio: DemoPoseProvider.aspectRatio)
        let session = makeSession(.squat, provider)
        var batches: [[FormEvent]] = []
        session.onEvents = { batches.append($0) }
        session.start()
        try await play(demoFrames(.squat, reps: 1...3), provider, session)
        #expect(batches.allSatisfy { !$0.isEmpty })
        let reps = batches.joined().compactMap { event -> FormEngine.RepResult? in
            if case .repCompleted(let rep) = event { rep } else { nil }
        }
        #expect(!reps.isEmpty)
        #expect(reps == session.completedReps)
        #expect(batches.joined().contains(.repStarted(index: 1)))
        session.stop()
    }

    @Test("An issue is shown with its joints and disappears after a while")
    func issueIsTemporary() async throws {
        let provider = FakeProvider(aspectRatio: DemoPoseProvider.aspectRatio)
        let session = makeSession(.squat, provider)
        session.start()
        let frames = demoFrames(.squat, reps: 1...3)
        // The shallow second rep is flagged when it ends, at about 5.2 s.
        let flagged = try #require(frames.firstIndex { $0.timestamp >= 5.3 })
        try await play(Array(frames[..<flagged]), provider, session)
        #expect(session.currentIssue == .insufficientDepth)
        #expect(session.problemJoints.contains(.leftKnee))
        try await play(Array(frames[flagged...]), provider, session)
        #expect(session.currentIssue == nil)
        #expect(session.problemJoints.isEmpty)
        session.stop()
    }

    @Test("Frames without a person ask the athlete to step in until the body is visible")
    func bodyNotVisible() async throws {
        let provider = FakeProvider(aspectRatio: DemoPoseProvider.aspectRatio)
        let session = makeSession(.squat, provider)
        session.start()
        try await play((0..<150).map { PoseFrame(timestamp: Double($0) / 30, joints: [:]) }, provider, session)
        #expect(session.currentIssue == .bodyNotVisible)
        try await play(demoFrames(.squat, reps: 1...1, timeShift: 5), provider, session)
        #expect(session.currentIssue != .bodyNotVisible)
        session.stop()
    }

    // MARK: - Pause and gaps

    @Test("A pause counts neither reps nor time, and numbering continues after it")
    func pause() async throws {
        let provider = FakeProvider(aspectRatio: DemoPoseProvider.aspectRatio)
        let session = makeSession(.squat, provider)
        var batches = 0
        session.onEvents = { _ in batches += 1 }
        session.start()
        // Stop in the middle of the second rep.
        let frames = demoFrames(.squat, reps: 1...2)
        try await play(frames.filter { $0.timestamp < 3.9 }, provider, session)
        #expect(session.repCount == 1)
        let elapsed = session.elapsed
        let batchesBefore = batches

        session.pause()
        try await play(demoFrames(.squat, reps: 3...5), provider, session)
        #expect(session.isPaused)
        #expect(session.repCount == 1)
        #expect(session.elapsed == elapsed)
        #expect(batches == batchesBefore)

        session.resume()
        try await play(demoFrames(.squat, reps: 6...7), provider, session)
        #expect(session.completedReps.map(\.summary.index).prefix(2) == [1, 2])
        #expect(abs(session.elapsed - elapsed - 2 * 2.6) < 0.1)
        // The interrupted rep must not swallow the pause.
        #expect(session.completedReps.allSatisfy { $0.summary.duration < 2.6 })
        session.stop()
    }

    @Test("A long gap between frames is not exercise time")
    func captureGap() async throws {
        let provider = FakeProvider(aspectRatio: DemoPoseProvider.aspectRatio)
        let session = makeSession(.squat, provider)
        session.start()
        try await play(demoFrames(.squat, reps: 1...1), provider, session)
        let elapsed = session.elapsed
        try await play(demoFrames(.squat, reps: 1...1, timeShift: 60), provider, session)
        #expect(session.elapsed < elapsed + 3)
        session.stop()
    }

    // MARK: - Lifecycle

    @Test("Stopping stops the provider and ignores later frames; results stay")
    func stop() async throws {
        let provider = FakeProvider(aspectRatio: DemoPoseProvider.aspectRatio)
        let session = makeSession(.squat, provider)
        session.start()
        try await play(demoFrames(.squat, reps: 1...2), provider, session)
        let reps = session.completedReps
        #expect(!reps.isEmpty)
        session.stop()
        #expect(session.phase == .stopped)
        provider.send(demoFrames(.squat, reps: 3...5))
        try await wait { provider.stops == 1 }
        #expect(session.completedReps == reps)
    }

    @Test("Starting again after a stop begins an empty set with a new provider")
    func restart() async throws {
        let providers = [FakeProvider(aspectRatio: 0.5625), FakeProvider(aspectRatio: 0.5625)]
        var used = 0
        let session = LiveWorkoutSession(exercise: .squat, makeProvider: { _ in
            defer { used += 1 }
            return providers[used]
        })
        session.start()
        try await play(demoFrames(.squat, reps: 1...2), providers[0], session)
        session.stop()
        session.start()
        #expect(session.repCount == 0)
        #expect(session.elapsed == 0)
        try await wait { session.phase == .running }
        // The first one was released before the second one started.
        #expect(providers[0].stops == 1)
        #expect(providers[1].starts == 1)
        session.stop()
    }

    @Test("The end of a recording ends the set")
    func providerFinishes() async throws {
        let provider = FakeProvider()
        let session = makeSession(.squat, provider)
        session.start()
        provider.finish()
        try await wait { session.phase == .stopped }
        #expect(provider.stops == 1)
    }

    @Test("Without a camera the demo athlete takes over")
    func fallsBackToDemo() async throws {
        let demo = FakeProvider()
        let session = LiveWorkoutSession(
            exercise: .squat,
            makeProvider: { _ in FakeProvider(startError: .cameraUnavailable) },
            makeFallback: { demo }
        )
        session.start()
        try await wait { session.phase == .running }
        #expect(session.isDemo)
        #expect(demo.starts == 1)
        session.stop()
    }

    @Test("Denied camera access does not start the demo")
    func accessDenied() async throws {
        let demo = FakeProvider()
        let session = LiveWorkoutSession(
            exercise: .squat,
            makeProvider: { _ in FakeProvider(startError: .cameraAccessDenied) },
            makeFallback: { demo }
        )
        session.start()
        try await wait { session.phase == .cameraDenied }
        #expect(!session.isDemo)
        #expect(demo.starts == 0)
    }

    // MARK: - Demo and report

    @Test("The demo provider delivers frames until it is stopped")
    func demoProvider() async throws {
        let provider = DemoPoseProvider(exercise: .pushUp)
        try await provider.start()
        var iterator = provider.frames.makeAsyncIterator()
        let first = try #require(await iterator.next())
        let second = try #require(await iterator.next())
        #expect(second.timestamp > first.timestamp)
        await provider.stop()
    }

    @Test("The whole demo athlete stays inside the visible part of the picture", arguments: Exercise.allCases)
    func demoFitsScreen(_ exercise: Exercise) {
        let size = CGSize(width: 402, height: 874)
        let mapping = OverlayMapping(imageAspectRatio: DemoPoseProvider.aspectRatio, viewSize: size)
        let outside = demoFrames(exercise, reps: 1...3)
            .flatMap(\.joints.values)
            .map { mapping.viewPoint($0.location) }
            .filter { !CGRect(origin: .zero, size: size).contains($0) }
        #expect(outside.isEmpty)
    }

    @Test("The provisional report has one entry per completed rep")
    func report() {
        let reps = [
            FormEngine.RepResult(
                summary: RepSummary(index: 1, startTime: 0, endTime: 2, minMetric: 80), issues: []
            ),
            FormEngine.RepResult(
                summary: RepSummary(index: 2, startTime: 2, endTime: 4, minMetric: 120), issues: [.insufficientDepth]
            ),
        ]
        let report = provisionalSetReport(exercise: .squat, reps: reps, duration: 4)
        #expect(report.reps.map(\.number) == [1, 2])
        #expect(report.reps[0].score == 100)
        #expect(report.reps[1].score < 100)
        #expect(report.reps[1].issues == [FormIssue.insufficientDepth.cue])
        #expect(report.duration == 4)
    }
}
