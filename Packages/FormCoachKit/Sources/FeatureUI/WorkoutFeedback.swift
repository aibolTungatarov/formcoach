import FormEngine
import Foundation
#if os(iOS)
import UIKit
#endif

/// Turns what happens in a set into voice cues and vibration, following the user's settings.
@MainActor
final class WorkoutFeedback {
    private let speaker: any CueSpeaking
    private let haptics: any HapticPlaying
    private let settings: () -> FeedbackSettings
    private var scheduler = CueScheduler()

    /// - Parameter settings: Read every time, so that a change applies to the running set.
    init(
        speaker: any CueSpeaking = SpeechCueSpeaker(),
        haptics: any HapticPlaying = DeviceHaptics(),
        settings: @escaping () -> FeedbackSettings = { FeedbackSettings(defaults: .standard) }
    ) {
        self.speaker = speaker
        self.haptics = haptics
        self.settings = settings
    }

    /// Prepares for a set and reports its events. Replaces the session's feedback callbacks.
    func follow(_ session: LiveWorkoutSession) {
        session.onStartEvents = { [weak self] in self?.handle($0, exercise: session.exercise) }
        session.onCountedFrame = { [weak self] events, time in self?.handle(events, at: time) }
        session.onPause = { [weak self] in self?.silence() }
    }

    func handle(_ events: [SetStarter.Event], exercise: Exercise) {
        for event in events {
            switch event {
            case .askToStepIntoFrame: say(FormIssue.bodyNotVisible.cue)
            case .askForStartPose: say(exercise.startPoseHint)
            case .countdown(let seconds): say(Self.spokenNumber(seconds), urgent: true)
            case .started:
                scheduler.reset()
                say(localized(ru: "Начали", en: "Go"), urgent: true)
                if settings().vibrates { haptics.play(.setStarted) }
            }
        }
    }

    func handle(_ events: [FormEvent], at time: TimeInterval) {
        let settings = settings()
        scheduler.configuration.countsReps = settings.countsReps
        if let cue = scheduler.update(events, at: time) {
            switch cue {
            case .issue(let issue): say(issue.cue, urgent: true)
            case .repCount(let count): say(Self.spokenNumber(count))
            }
        }
        guard settings.vibrates, let haptic = Self.haptic(for: events) else { return }
        haptics.play(haptic)
    }

    func restIsOver(nextSet: Int) {
        let number = Self.spokenNumber(nextSet)
        say(localized(ru: "Отдых окончен. Подход \(number)", en: "Rest is over. Set \(number)"))
        if settings().vibrates { haptics.play(.restOver) }
    }

    func silence() {
        scheduler.dropWaiting()
        speaker.stop()
    }

    private func say(_ text: String, urgent: Bool = false) {
        guard settings().speaks else { return }
        speaker.say(text, urgent: urgent)
    }

    /// A serious mistake matters more than the rep it happened in.
    private static func haptic(for events: [FormEvent]) -> WorkoutHaptic? {
        var result: WorkoutHaptic?
        for event in events {
            switch event {
            case .issue(let issue) where issue.severity == .critical: return .criticalIssue
            case .repCompleted: result = .repCompleted
            default: break
            }
        }
        return result
    }

    /// In words, because the synthesizer may read a bare digit as an ordinal or with a wrong ending.
    static func spokenNumber(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = AppLanguage.current.locale
        formatter.numberStyle = .spellOut
        return formatter.string(from: number as NSNumber) ?? String(number)
    }
}

// MARK: - Vibration

enum WorkoutHaptic: Equatable {
    case setStarted, repCompleted, criticalIssue, restOver
}

@MainActor
protocol HapticPlaying {
    func play(_ haptic: WorkoutHaptic)
}

@MainActor
struct DeviceHaptics: HapticPlaying {
    nonisolated init() {}

    func play(_ haptic: WorkoutHaptic) {
        #if os(iOS)
        switch haptic {
        case .repCompleted: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .criticalIssue: UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .setStarted, .restOver: UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        #endif
    }
}

extension Exercise {
    /// Asks the athlete to take the pose that `SetStarter` waits for.
    var startPoseHint: String {
        switch self {
        case .squat: localized(ru: "Встань прямо, боком к камере", en: "Stand tall with your side to the camera")
        case .pushUp: localized(ru: "Прими упор лёжа на прямых руках", en: "Get into a push-up position with straight arms")
        case .lunge: localized(ru: "Встань прямо и выпрями ноги", en: "Stand tall with straight legs")
        }
    }
}
