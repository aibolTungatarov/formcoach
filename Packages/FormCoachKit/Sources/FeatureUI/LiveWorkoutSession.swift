import Foundation
import FormEngine
import Observation
import PoseKit

/// One set in front of the camera: runs poses from a `PoseProvider` through smoothing and the
/// exercise's analyzer, and publishes what the workout screen shows.
///
/// `start()` begins a new set with a new provider, so the same session can be reused after `stop()`.
@MainActor
@Observable
final class LiveWorkoutSession {
    enum Phase: Equatable {
        case idle
        case starting
        /// The picture is live, but nothing is counted until the athlete is in position.
        case positioning
        case running
        /// The set is over: `stop()` was called or the provider ran out of frames.
        /// The results stay available.
        case stopped
        case cameraDenied
        case failed
    }

    typealias ProviderFactory = @MainActor (CameraPoseProvider.Position) -> any PoseProvider

    let exercise: Exercise

    private(set) var phase = Phase.idle
    private(set) var isPaused = false
    /// What the athlete still has to do before the set starts. Meaningful while `positioning`.
    private(set) var startState: SetStarter.State
    /// Number of the current set, from 1. Sets without a counted rep don't take a number.
    private(set) var setNumber = 1
    /// `true` while the poses come from the synthetic athlete instead of a camera.
    private(set) var isDemo = false

    /// The latest smoothed pose. Keeps updating during a pause, as the camera preview does.
    private(set) var frame: PoseFrame?
    /// Width / height of the image `frame` belongs to.
    private(set) var imageAspectRatio: Double?

    /// Exercise time in seconds: excludes pauses and periods without images.
    private(set) var elapsed: TimeInterval = 0
    /// When the set started running; `nil` before that.
    private(set) var startedAt: Date?
    /// Reps completed in this set. Indices are consecutive and times are in `elapsed` seconds.
    private(set) var completedReps: [FormEngine.RepResult] = []
    var repCount: Int { completedReps.count }

    /// The issue to show the athlete now; disappears after `issueDisplayTime`.
    private(set) var currentIssue: FormIssue?
    var problemJoints: Set<Joint> { currentIssue?.affectedJoints ?? [] }

    /// The running camera, for the preview; `nil` in the demo.
    private(set) var camera: CameraPoseProvider?
    /// `nil` until the camera runs.
    private(set) var cameraState: CameraPoseProvider.State?

    /// Called with every non-empty batch of events from the analyzer, after the session's own
    /// state has been updated. Rep indices and times match `completedReps`.
    @ObservationIgnored var onEvents: (([FormEvent]) -> Void)?

    // For `WorkoutFeedback`.
    @ObservationIgnored var onStartEvents: (([SetStarter.Event]) -> Void)?
    /// Called for every counted frame, also without events, with the set's time in seconds.
    @ObservationIgnored var onCountedFrame: (([FormEvent], TimeInterval) -> Void)?
    @ObservationIgnored var onPause: (() -> Void)?

    private static let issueDisplayTime: TimeInterval = 2
    /// A longer gap between frames means that capture was interrupted, not that it is slow.
    private static let maximumFrameGap: TimeInterval = 1

    @ObservationIgnored private let makeProvider: ProviderFactory
    @ObservationIgnored private let makeFallback: (@MainActor () -> any PoseProvider)?
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var cameraPosition = CameraPoseProvider.Position.front

    @ObservationIgnored private var smoother = PoseSmoother()
    @ObservationIgnored private var analyzer: any ExerciseAnalyzer
    @ObservationIgnored private var starter: SetStarter
    private let waitsForStartPose: Bool
    /// Reps completed before the analyzer was last reset; it numbers its own reps from 1.
    @ObservationIgnored private var repIndexOffset = 0
    @ObservationIgnored private var lastTimestamp: TimeInterval?
    @ObservationIgnored private var issueShownAt: TimeInterval = 0

    /// A session with the live camera, or the demo athlete if the device has no camera.
    convenience init(exercise: Exercise) {
        self.init(
            exercise: exercise,
            makeProvider: { CameraPoseProvider(position: $0) },
            makeFallback: { DemoPoseProvider(exercise: exercise) },
            waitsForStartPose: true
        )
    }

    /// - Parameters:
    ///   - makeProvider: Creates the pose source for each set.
    ///   - makeFallback: Creates the source to use when the first one throws `cameraUnavailable`.
    ///   - waitsForStartPose: Count only after the athlete has taken the start pose; otherwise
    ///     from the first frame.
    init(
        exercise: Exercise,
        makeProvider: @escaping ProviderFactory,
        makeFallback: (@MainActor () -> any PoseProvider)? = nil,
        waitsForStartPose: Bool = false
    ) {
        self.exercise = exercise
        self.makeProvider = makeProvider
        self.makeFallback = makeFallback
        self.analyzer = exercise.makeAnalyzer()
        self.waitsForStartPose = waitsForStartPose
        starter = SetStarter(exercise: exercise)
        startState = starter.state
    }

    // MARK: - Control

    /// Starts a new set from zero. Does nothing while one is running.
    /// - Parameter number: The set's number in the saved workout, which may have begun on another
    ///   screen. A set that could not be saved still takes a number, so a smaller one is ignored.
    func start(number: Int = 1) {
        guard !isActive else { return }
        if !completedReps.isEmpty { setNumber += 1 }
        setNumber = max(setNumber, number)
        resetSet()
        phase = .starting
        // The previous provider must release the camera first.
        let previous = runTask
        runTask = Task {
            await previous?.value
            await run()
        }
    }

    /// Ends the set and stops the provider. The results stay available.
    func stop() {
        runTask?.cancel()
        if isActive { phase = .stopped }
    }

    private var isActive: Bool { phase == .starting || phase == .positioning || phase == .running }

    /// Starts counting without waiting for the start pose.
    func startCounting() {
        guard phase == .positioning else { return }
        restartTracking()
        phase = .running
        startedAt = .now
    }

    func togglePause() {
        if isPaused { resume() } else { pause() }
    }

    /// Stops counting reps and time. A rep in progress is discarded.
    func pause() {
        guard !isPaused else { return }
        isPaused = true
        restartTracking()
        onPause?()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        lastTimestamp = nil
    }

    /// Switches between the front and the back camera. The choice is kept for the next set.
    func switchCamera() {
        guard let camera, let current = cameraState?.position else { return }
        Task {
            do {
                try await camera.setPosition(current.opposite)
                cameraPosition = current.opposite
            } catch {
                // There is no other camera, or it is busy: the current one keeps running.
            }
        }
    }

    // MARK: - Running

    private func run() async {
        guard !Task.isCancelled else { return }
        var provider = makeProvider(cameraPosition)
        var usesFallback = false
        do {
            do {
                try await provider.start()
            } catch PoseProviderError.cameraUnavailable {
                guard let makeFallback else { throw PoseProviderError.cameraUnavailable }
                provider = makeFallback()
                usesFallback = true
                try await provider.start()
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = error as? PoseProviderError == .cameraAccessDenied ? .cameraDenied : .failed
            return
        }

        var stateUpdates: Task<Void, Never>?
        if !Task.isCancelled {
            phase = .positioning
            if !waitsForStartPose { startCounting() }
            isDemo = usesFallback
            if let camera = provider as? CameraPoseProvider {
                self.camera = camera
                stateUpdates = Task { await followState(of: camera) }
            }
            for await frame in provider.frames {
                guard !Task.isCancelled else { break }
                process(frame, aspectRatio: provider.imageAspectRatio)
            }
        }

        stateUpdates?.cancel()
        await provider.stop()
        camera = nil
        cameraState = nil
        if !Task.isCancelled { phase = .stopped }
    }

    private func followState(of camera: CameraPoseProvider) async {
        for await state in camera.states {
            guard !Task.isCancelled else { return }
            // The other camera sees a different picture, so the old track is meaningless.
            if let previous = cameraState, previous.position != state.position { restartTracking() }
            cameraState = state
        }
    }

    private func resetSet() {
        completedReps = []
        startedAt = nil
        elapsed = 0
        isPaused = false
        isDemo = false
        frame = nil
        restartTracking()
    }

    /// Forgets the movement seen so far, including a rep in progress, but keeps completed reps.
    private func restartTracking() {
        smoother.reset()
        analyzer.reset()
        starter.reset()
        startState = starter.state
        repIndexOffset = completedReps.count
        lastTimestamp = nil
        currentIssue = nil
    }

    // MARK: - Frames

    private func process(_ rawFrame: PoseFrame, aspectRatio: Double?) {
        if aspectRatio != imageAspectRatio {
            // The device was turned: coordinates are not comparable with earlier ones.
            restartTracking()
            imageAspectRatio = aspectRatio
            analyzer.aspectRatio = aspectRatio ?? 1
        }
        let gap = lastTimestamp.map { rawFrame.timestamp - $0 } ?? 0
        if gap < 0 || gap > Self.maximumFrameGap { restartTracking() }
        lastTimestamp = rawFrame.timestamp

        let smoothed = smoother.smooth(rawFrame)
        frame = smoothed
        if phase == .positioning {
            let events = starter.process(smoothed, aspectRatio: aspectRatio ?? 1)
            if startState != starter.state { startState = starter.state }
            if starter.state == .started { startCounting() }
            if !events.isEmpty { onStartEvents?(events) }
            return
        }
        guard !isPaused else { return }

        if gap > 0, gap <= Self.maximumFrameGap { elapsed += gap }
        let events = analyzer.process(PoseFrame(timestamp: elapsed, joints: smoothed.joints)).map(renumbered)
        for case .repCompleted(let rep) in events { completedReps.append(rep) }
        updateCurrentIssue(with: events)
        if !events.isEmpty { onEvents?(events) }
        onCountedFrame?(events, elapsed)
    }

    private func renumbered(_ event: FormEvent) -> FormEvent {
        switch event {
        case .repStarted(let index):
            return .repStarted(index: index + repIndexOffset)
        case .repCompleted(var rep):
            rep.summary.index += repIndexOffset
            return .repCompleted(rep)
        case .reachedBottom, .issue:
            return event
        }
    }

    private func updateCurrentIssue(with events: [FormEvent]) {
        if let shown = currentIssue {
            let isOver = shown == .bodyNotVisible
                // It is reported once, so it stays until the analyzer can measure the body again.
                ? analyzer.currentMetric != nil
                : elapsed - issueShownAt >= Self.issueDisplayTime
            if isOver { currentIssue = nil }
        }
        let newIssues = events.compactMap { event -> FormIssue? in
            if case .issue(let issue) = event { issue } else { nil }
        }
        guard let worst = newIssues.max(by: { $0.severity < $1.severity }) else { return }
        // A minor cue does not replace a more serious one that has just appeared.
        if let shown = currentIssue, shown != .bodyNotVisible, shown.severity > worst.severity { return }
        currentIssue = worst
        issueShownAt = elapsed
    }
}

extension FormIssue {
    /// The joints to highlight on the skeleton for this issue.
    var affectedJoints: Set<Joint> {
        switch self {
        case .insufficientDepth: [.leftHip, .rightHip, .leftKnee, .rightKnee]
        case .kneesCaveIn: [.leftKnee, .rightKnee]
        case .torsoTooFarForward: [.neck, .leftShoulder, .rightShoulder]
        case .hipsSagging, .hipsTooHigh: [.root, .leftHip, .rightHip]
        case .bodyNotVisible: []
        }
    }
}
