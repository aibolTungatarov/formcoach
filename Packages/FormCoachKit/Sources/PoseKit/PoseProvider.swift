import Foundation
import FormEngine

/// A source of body poses: the live camera, a recorded video or test fixtures.
///
/// Implementations publish one `PoseFrame` per processed image through `frames`.
/// `frames` is a single stream for the provider's whole lifetime: iterate it once,
/// and call `start()` / `stop()` to control capture.
public protocol PoseProvider: Sendable {
    /// Detected poses, in capture order. An image in which nobody is visible gives a frame
    /// without joints, so that analyzers can report `bodyNotVisible`.
    var frames: AsyncStream<PoseFrame> { get }

    /// Width / height of the images the poses were detected in, after rotation to upright.
    /// It is the `aspectRatio` analyzers and the skeleton overlay need. `nil` until it is known.
    /// Can change while running, when the device rotates.
    var imageAspectRatio: Double? { get }

    /// Starts producing frames. Throws if capture cannot begin
    /// (no camera permission, unreadable file, ...).
    func start() async throws

    /// Stops producing frames. Safe to call more than once.
    func stop() async
}

extension PoseProvider {
    public var imageAspectRatio: Double? { nil }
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
