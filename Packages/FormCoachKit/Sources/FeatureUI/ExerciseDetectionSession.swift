import ExerciseML
import FormEngine
import Foundation
import Observation
import PoseKit

/// Watches the athlete until it is clear which exercise they are doing.
///
/// The athlete stands too far away to press anything, so a recognized exercise is selected by
/// itself after `confirmationTime`. Until then, and at any time before, another one can be chosen.
@MainActor
@Observable
final class ExerciseDetectionSession {
    enum Phase: Equatable {
        case starting
        case watching
        /// Will be selected when the seconds run out.
        case recognized(Exercise, secondsLeft: Int)
        case finished
        case cameraDenied
        case failed
    }

    typealias ProviderFactory = @MainActor () -> any PoseProvider

    static let confirmationTime: TimeInterval = 3

    private(set) var phase = Phase.starting
    private(set) var frame: PoseFrame?
    private(set) var imageAspectRatio: Double?
    /// `true` while the poses come from the synthetic athlete instead of a camera.
    private(set) var isDemo = false
    private(set) var camera: CameraPoseProvider?
    private(set) var cameraState: CameraPoseProvider.State?
    /// `false` while nobody can be seen well enough to recognize anything.
    private(set) var isBodyVisible = false
    /// How close the recognition is, 0...1.
    private(set) var progress = 0.0

    /// Called once, after the camera has been released, so that the workout can use it.
    @ObservationIgnored var onSelect: ((Exercise) -> Void)?

    @ObservationIgnored private let makeProvider: ProviderFactory
    @ObservationIgnored private let makeFallback: ProviderFactory
    @ObservationIgnored private let makeClassifier: () throws -> any ExerciseClassifier
    @ObservationIgnored private var selector: ExerciseSelector?
    @ObservationIgnored private var smoother = PoseSmoother()
    @ObservationIgnored private var recognizedAt: TimeInterval?
    @ObservationIgnored private var runTask: Task<Void, Never>?

    init(
        makeProvider: @escaping ProviderFactory = { CameraPoseProvider(position: .front) },
        makeFallback: @escaping ProviderFactory = { DemoPoseProvider(exercise: DetectionDemo.nextExercise()) },
        makeClassifier: @escaping () throws -> any ExerciseClassifier = { try CoreMLExerciseClassifier() }
    ) {
        self.makeProvider = makeProvider
        self.makeFallback = makeFallback
        self.makeClassifier = makeClassifier
    }

    // MARK: - Control

    func start() {
        guard runTask == nil else { return }
        phase = .starting
        runTask = Task {
            await run()
            runTask = nil
        }
    }

    func stop() {
        runTask?.cancel()
    }

    /// Ends the detection with the recognized exercise or the one the user has chosen instead.
    func select(_ exercise: Exercise) {
        guard phase != .finished else { return }
        phase = .finished
        let running = runTask
        running?.cancel()
        Task {
            await running?.value
            onSelect?(exercise)
        }
    }

    /// The recognized exercise is wrong: looks again from the beginning.
    func retry() {
        guard case .recognized = phase else { return }
        phase = .watching
        restart()
    }

    private func restart() {
        selector?.reset()
        smoother.reset()
        recognizedAt = nil
        progress = 0
    }

    // MARK: - Running

    private func run() async {
        var provider = makeProvider()
        do {
            selector = ExerciseSelector(classifier: try makeClassifier())
            do {
                try await provider.start()
            } catch PoseProviderError.cameraUnavailable {
                provider = makeFallback()
                try await provider.start()
                isDemo = true
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = error as? PoseProviderError == .cameraAccessDenied ? .cameraDenied : .failed
            return
        }

        var stateUpdates: Task<Void, Never>?
        if !Task.isCancelled {
            phase = .watching
            if let camera = provider as? CameraPoseProvider {
                self.camera = camera
                stateUpdates = Task {
                    for await state in camera.states {
                        guard !Task.isCancelled else { return }
                        cameraState = state
                    }
                }
            }
            for await frame in provider.frames {
                guard !Task.isCancelled, phase != .finished else { break }
                process(frame, aspectRatio: provider.imageAspectRatio)
            }
        }
        stateUpdates?.cancel()
        await provider.stop()
        camera = nil
        cameraState = nil
        // The pictures ended by themselves, e.g. the camera broke.
        if !Task.isCancelled, phase != .finished { phase = .failed }
    }

    private func process(_ rawFrame: PoseFrame, aspectRatio: Double?) {
        if aspectRatio != imageAspectRatio {
            imageAspectRatio = aspectRatio
            restart()
            if case .recognized = phase { phase = .watching }
        }
        // The smoothed pose is only for the screen: the model is trained on unsmoothed ones.
        frame = smoother.smooth(rawFrame)

        if case .recognized(let exercise, _) = phase, let recognizedAt {
            let left = Self.confirmationTime - (rawFrame.timestamp - recognizedAt)
            if left <= 0 {
                select(exercise)
            } else {
                let next = Phase.recognized(exercise, secondsLeft: Int(left.rounded(.up)))
                if phase != next { phase = next }
            }
            return
        }

        do {
            let exercise = try selector?.process(rawFrame, aspectRatio: aspectRatio ?? 1)
            isBodyVisible = rawFrame.hasTorso
            progress = selector?.progress ?? 0
            if let exercise {
                recognizedAt = rawFrame.timestamp
                phase = .recognized(exercise, secondsLeft: Int(Self.confirmationTime))
            }
        } catch {
            stop()
            phase = .failed
        }
    }
}

extension PoseFrame {
    fileprivate var hasTorso: Bool {
        (point(.leftShoulder) ?? point(.rightShoulder) ?? point(.neck)) != nil
            && (point(.leftHip) ?? point(.rightHip) ?? point(.root)) != nil
    }
}

/// The demo athlete does another exercise every time, to show that it is really recognized.
@MainActor
enum DetectionDemo {
    private static var count = 0

    static func nextExercise() -> Exercise {
        defer { count += 1 }
        return Exercise.allCases[count % Exercise.allCases.count]
    }
}
