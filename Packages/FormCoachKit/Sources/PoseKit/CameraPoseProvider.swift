#if canImport(AVFoundation) && canImport(Vision)
import AVFoundation
import CoreVideo
import FormEngine
import ImageIO
import Vision

/// Live camera pose provider.
///
/// Stage 0: skeleton only, `start()` throws `PoseProviderError.notImplemented`.
/// Stage 1 plan:
/// - TODO(stage 1): check `AVCaptureDevice.authorizationStatus(for: .video)` and request access.
/// - TODO(stage 1): configure an `AVCaptureSession` (front/back `AVCaptureDevice`, 720p preset is enough)
///   with an `AVCaptureVideoDataOutput`, `alwaysDiscardsLateVideoFrames = true`, on a dedicated serial queue.
/// - TODO(stage 1): in `captureOutput(_:didOutput:from:)` run `VisionPoseDetector.detect(in:...)`
///   on the pixel buffer, at most one request in flight (drop frames while busy), target 30 fps.
/// - TODO(stage 1): timestamps from `CMSampleBufferGetPresentationTimeStamp`, relative to the first frame.
/// - TODO(stage 1): pass the right `CGImagePropertyOrientation` for the device orientation and
///   `mirrored: true` for the front camera.
/// - TODO(stage 1): expose the session (or a preview layer factory) for the SwiftUI camera preview.
/// - TODO(stage 1): handle interruptions (`AVCaptureSession.wasInterruptedNotification`) and thermal state.
public actor CameraPoseProvider: PoseProvider {
    public enum Position: Sendable { case front, back }

    public nonisolated let frames: AsyncStream<PoseFrame>
    private let continuation: AsyncStream<PoseFrame>.Continuation
    private let position: Position
    private var isRunning = false

    public init(position: Position = .front) {
        self.position = position
        // Only the newest pose matters for live feedback; drop stale ones.
        let (stream, continuation) = AsyncStream.makeStream(of: PoseFrame.self, bufferingPolicy: .bufferingNewest(1))
        self.frames = stream
        self.continuation = continuation
    }

    public func start() async throws {
        guard !isRunning else { return }
        // TODO(stage 1): build and start the AVCaptureSession described above.
        throw PoseProviderError.notImplemented
    }

    public func stop() async {
        // TODO(stage 1): stop the capture session.
        isRunning = false
    }

    /// Hands a detected frame to consumers. Called from the capture pipeline.
    func publish(_ frame: PoseFrame) {
        continuation.yield(frame)
    }

    deinit {
        continuation.finish()
    }
}

/// Runs Vision's body pose request (Swift Vision API, `DetectHumanBodyPoseRequest`) on one image.
public enum VisionPoseDetector {
    /// Detects the most confident person in the pixel buffer.
    /// - Returns: The pose in FormEngine coordinates, or `nil` when nobody is visible.
    public static func detect(
        in pixelBuffer: CVPixelBuffer,
        orientation: CGImagePropertyOrientation? = nil,
        timestamp: TimeInterval,
        mirrored: Bool = false
    ) async throws -> PoseFrame? {
        let request = DetectHumanBodyPoseRequest()
        let observations = try await request.perform(on: pixelBuffer, orientation: orientation)
        guard let best = observations.max(by: { $0.confidence < $1.confidence }) else { return nil }
        return PoseFrame(observation: best, timestamp: timestamp, mirrored: mirrored)
    }
}
#endif
