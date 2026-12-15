import Foundation
import FormEngine

/// A source of body poses: the live camera, a recorded video or test fixtures.
///
/// Implementations publish one `PoseFrame` per processed image through `frames`.
/// `frames` is a single stream for the provider's whole lifetime: iterate it once,
/// and call `start()` / `stop()` to control capture.
public protocol PoseProvider: Sendable {
    /// Detected poses, in capture order. Frames without a person are skipped.
    var frames: AsyncStream<PoseFrame> { get }

    /// Starts producing frames. Throws if capture cannot begin
    /// (no camera permission, unreadable file, ...).
    func start() async throws

    /// Stops producing frames. Safe to call more than once.
    func stop() async
}

/// Errors shared by the pose providers.
public enum PoseProviderError: Error, Sendable, Equatable {
    /// The user has not granted camera access.
    case cameraAccessDenied
    /// No suitable capture device was found (e.g. the simulator).
    case cameraUnavailable
    /// The video file could not be opened or has no video track.
    case unreadableVideo(URL)
    /// Implementation is scheduled for a later stage of the roadmap.
    case notImplemented
}
