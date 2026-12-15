import Foundation
import FormEngine

/// Runs pose detection over a recorded video, e.g. reference clips used to tune and
/// regression-test the form rules without standing in front of the camera.
///
/// Stage 0: skeleton only, `start()` throws `PoseProviderError.notImplemented`.
/// - TODO(stage 1): open the file with `AVURLAsset` and read frames via `AVAssetReader`
///   (`AVAssetReaderTrackOutput`, BGRA pixel format).
/// - TODO(stage 1): run `VisionPoseDetector.detect(in:...)` on each frame, using the
///   presentation timestamp as `PoseFrame.timestamp`, honoring the track's `preferredTransform`.
/// - TODO(stage 1): `realTime == false` should process as fast as possible (tests);
///   `realTime == true` should pace frames to the video's timeline (demo mode).
/// - TODO(stage 2): cache detected frames as JSON next to the video (PoseFrame is Codable)
///   so FormEngine tests can replay them on Linux.
public actor VideoFilePoseProvider: PoseProvider {
    public nonisolated let url: URL
    public nonisolated let realTime: Bool

    public nonisolated let frames: AsyncStream<PoseFrame>
    private let continuation: AsyncStream<PoseFrame>.Continuation

    public init(url: URL, realTime: Bool = false) {
        self.url = url
        self.realTime = realTime
        // Offline processing must not drop frames.
        let (stream, continuation) = AsyncStream.makeStream(of: PoseFrame.self, bufferingPolicy: .unbounded)
        self.frames = stream
        self.continuation = continuation
    }

    public func start() async throws {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw PoseProviderError.unreadableVideo(url)
        }
        // TODO(stage 1): read and process the video as described above, then call `continuation.finish()`.
        throw PoseProviderError.notImplemented
    }

    public func stop() async {
        continuation.finish()
    }
}
