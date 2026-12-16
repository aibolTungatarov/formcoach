import Foundation
import FormEngine
import Synchronization

/// Decides which camera images are worth running detection on: at most one detection is in
/// flight, and accepted images are at least `minimumInterval` apart. Pure, so it is unit-tested.
struct DetectionGate: Sendable {
    /// Minimum time between two accepted images; raised when the device gets hot.
    var minimumInterval: TimeInterval = 0
    private(set) var isBusy = false
    private var lastAccepted: TimeInterval?

    /// Camera timestamps jitter by a few milliseconds; without a tolerance a 15 fps limit on a
    /// 30 fps stream would sometimes skip two images instead of one.
    private static let jitterTolerance: TimeInterval = 0.005

    /// Returns `true` and becomes busy if the image taken at `timestamp` should be processed.
    mutating func admit(at timestamp: TimeInterval) -> Bool {
        guard !isBusy else { return false }
        if let lastAccepted, timestamp >= lastAccepted,
           timestamp - lastAccepted < minimumInterval - Self.jitterTolerance {
            return false
        }
        isBusy = true
        lastAccepted = timestamp
        return true
    }

    /// Call when the detection that `admit(at:)` allowed has ended, successfully or not.
    mutating func finish() {
        isBusy = false
    }

    /// Detection rate for a thermal state: full speed until the system reports real pressure.
    static func minimumInterval(for thermalState: ProcessInfo.ThermalState) -> TimeInterval {
        switch thermalState {
        case .nominal, .fair: 0
        case .serious: 1.0 / 15
        case .critical: 1.0 / 8
        @unknown default: 0
        }
    }
}

/// Runs an asynchronous detector on live images and drops the images that arrive while it is busy.
///
/// Because only one detection runs at a time, results come out in capture order.
final class PoseDetectionPipeline<Image: Sendable>: Sendable {
    typealias Detector = @Sendable (Image) async throws -> PoseFrame?

    private let gate = Mutex(DetectionGate())
    private let detector: Detector
    private let onResult: @Sendable (Image, PoseFrame?) -> Void

    /// - Parameter onResult: Called after each successful detection, with `nil` when nobody is
    ///   visible. Failed detections are skipped: the next image arrives within milliseconds.
    init(detector: @escaping Detector, onResult: @escaping @Sendable (Image, PoseFrame?) -> Void) {
        self.detector = detector
        self.onResult = onResult
    }

    func setMinimumInterval(_ interval: TimeInterval) {
        gate.withLock { $0.minimumInterval = interval }
    }

    /// Starts detection on `image`, or returns `false` if the image was dropped.
    @discardableResult
    func submit(_ image: Image, timestamp: TimeInterval) -> Bool {
        guard gate.withLock({ $0.admit(at: timestamp) }) else { return false }
        Task(priority: .userInitiated) {
            do {
                onResult(image, try await detector(image))
            } catch {
                // Skipped; see `init`.
            }
            gate.withLock { $0.finish() }
        }
        return true
    }
}
