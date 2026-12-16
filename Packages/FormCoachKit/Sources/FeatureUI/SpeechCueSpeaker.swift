import AVFoundation
import FormEngine

protocol CueSpeaking: Sendable {
    /// Speaks a short phrase. An urgent one replaces what is being said; any other is skipped
    /// while the speaker is busy, because a late cue is worse than none.
    func say(_ text: String, urgent: Bool)
    func stop()
}

/// Speaks cues in the language of the app and lowers other audio, such as music, while doing it.
///
/// Activating the audio session can block for a noticeable time, so everything runs on a queue
/// of its own instead of the main thread.
final class SpeechCueSpeaker: NSObject, CueSpeaking, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    // @unchecked: the state below is only touched on `queue`.
    private let queue = DispatchQueue(label: "dev.aibol.formcoach.speech", qos: .userInitiated)
    private var synthesizer: AVSpeechSynthesizer?
    private var current: AVSpeechUtterance?

    func say(_ text: String, urgent: Bool) {
        queue.async { [self] in
            guard urgent || current == nil, let voice = Self.voice else { return }
            let synthesizer = synthesizer ?? makeSynthesizer()
            if current != nil { synthesizer.stopSpeaking(at: .immediate) }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = voice
            // Slightly faster than normal: a cue must fit into the rep it is about.
            utterance.rate = min(AVSpeechUtteranceDefaultSpeechRate * 1.1, AVSpeechUtteranceMaximumSpeechRate)
            current = utterance
            duckOtherAudio(true)
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        queue.async { [self] in
            guard current != nil else { return }
            current = nil
            synthesizer?.stopSpeaking(at: .immediate)
            duckOtherAudio(false)
        }
    }

    /// `false` if the device has no voice for the app's language; then nothing is spoken.
    static var isAvailable: Bool { voice != nil }

    /// The best downloaded voice, otherwise the system's default one. English also has novelty
    /// voices, which are no good for a coach.
    private static let voice: AVSpeechSynthesisVoice? = {
        let language = AppLanguage.current.voiceLanguage
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == language && $0.quality != .default && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: language)
    }()

    private func makeSynthesizer() -> AVSpeechSynthesizer {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        self.synthesizer = synthesizer
        return synthesizer
    }

    private func duckOtherAudio(_ isOn: Bool) {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // If this fails, for example during a phone call, the set goes on without voice cues.
        if isOn {
            try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try? session.setActive(true)
        } else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        #endif
    }

    // MARK: - AVSpeechSynthesizerDelegate

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finished(ObjectIdentifier(utterance))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finished(ObjectIdentifier(utterance))
    }

    private func finished(_ utterance: ObjectIdentifier) {
        queue.async { [self] in
            // A replaced utterance also ends, but the new one is already being spoken.
            guard let current, ObjectIdentifier(current) == utterance else { return }
            self.current = nil
            duckOtherAudio(false)
        }
    }
}
