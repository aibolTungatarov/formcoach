import ExerciseML
import FormEngine
import Foundation

/// A labeled sequence of poses: synthetic, or extracted from a real video.
public struct PoseRecording: Codable, Sendable {
    public var label: ExerciseLabel
    /// Who performs it. Recordings of one subject never end up on both sides of a split.
    public var subject: String
    /// What exactly is shown, e.g. the kind of `other` movement or the video's file name.
    public var detail: String
    /// `true` if the poses were generated, `false` if they come from a video of a person.
    public var isSynthetic: Bool
    public var aspectRatio: Double
    public var frames: [PoseFrame]

    public init(
        label: ExerciseLabel, subject: String, detail: String, isSynthetic: Bool, aspectRatio: Double, frames: [PoseFrame]
    ) {
        self.label = label
        self.subject = subject
        self.detail = detail
        self.isSynthetic = isSynthetic
        self.aspectRatio = aspectRatio
        self.frames = frames
    }

    /// Features of overlapping windows, one window every `stride` seconds.
    /// Windows in which the body is not visible are left out, as in the app.
    public func windows(stride: TimeInterval = 1) -> [PoseWindowFeatures] {
        guard let first = frames.first?.timestamp, let last = frames.last?.timestamp else { return [] }
        let duration = PoseWindowFeatures.windowDuration
        var windows: [PoseWindowFeatures] = []
        var start = first
        while start + duration * 0.95 <= last {
            let window = frames.filter { $0.timestamp >= start && $0.timestamp <= start + duration }
            if let features = PoseWindowFeatures(window, aspectRatio: aspectRatio) { windows.append(features) }
            start += stride
        }
        return windows
    }
}

/// SplitMix64: the same seed gives the same dataset on every machine.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension SeededGenerator {
    mutating func number(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }
    mutating func chance(_ probability: Double) -> Bool { number(0...1) < probability }
    /// Normally distributed, with mean 0 and deviation 1.
    mutating func noise() -> Double {
        (-2 * log(number(1e-12...1))).squareRoot() * cos(2 * .pi * number(0...1))
    }
}
