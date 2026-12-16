#if canImport(AVFoundation) && canImport(Vision)
import AVFoundation
import FormEngine
import Foundation
import ImageIO

/// Runs pose detection over a recorded video, e.g. reference clips used to tune and
/// regression-test the form rules without standing in front of the camera.
///
/// `frames` finishes when the video ends or `stop()` is called, so one provider plays a video once.
/// Timestamps are presentation times relative to the first image.
/// - TODO(stage 2): cache detected frames as JSON next to the video (PoseFrame is Codable)
///   so FormEngine tests can replay them on Linux.
public actor VideoFilePoseProvider: PoseProvider {
    typealias Detector = @Sendable (PoseImage) async throws -> PoseFrame?

    public nonisolated let url: URL
    /// `true` paces frames to the video's timeline and skips images detection is too slow for;
    /// `false` processes every image as fast as possible.
    public nonisolated let realTime: Bool

    public nonisolated let frames: AsyncStream<PoseFrame>
    private let continuation: AsyncStream<PoseFrame>.Continuation

    public nonisolated var imageAspectRatio: Double? { aspectRatio.value }
    private nonisolated let aspectRatio = AspectRatioBox()

    /// In real time mode, images later than this are skipped instead of analyzed.
    private static let maximumLag: Duration = .milliseconds(100)

    private enum Phase { case idle, starting, reading, finished }
    private var phase = Phase.idle
    private let detector: Detector
    private var reading: Task<Void, Never>?

    public init(url: URL, realTime: Bool = false) {
        self.init(url: url, realTime: realTime, detector: { try await VisionPoseDetector.detect(in: $0) })
    }

    /// For tests, which cannot rely on Vision in the simulator.
    init(url: URL, realTime: Bool, detector: @escaping Detector) {
        self.url = url
        self.realTime = realTime
        self.detector = detector
        // Offline processing must not drop frames.
        let (stream, continuation) = AsyncStream.makeStream(of: PoseFrame.self, bufferingPolicy: .unbounded)
        self.frames = stream
        self.continuation = continuation
    }

    deinit {
        continuation.finish()
    }

    /// Opens the video and starts detection. Throws `unreadableVideo` if the file is missing, is
    /// not a video or cannot be decoded. Does nothing if already started or stopped.
    public func start() async throws {
        guard phase == .idle else { return }
        phase = .starting
        do {
            let source = try await openVideo()
            guard phase == .starting else { return source.reader.cancelReading() }
            phase = .reading
            reading = Task { await self.read(source) }
        } catch {
            finish()
            throw PoseProviderError.unreadableVideo(url)
        }
    }

    public func stop() async {
        reading?.cancel()
        finish()
    }

    private func finish() {
        phase = .finished
        reading = nil
        continuation.finish()
    }

    // MARK: - Reading

    /// `@unchecked Sendable`: the reader is created in `openVideo()`, handed over once to the
    /// reading task and used only there, inside this actor.
    private struct Source: @unchecked Sendable {
        let reader: AVAssetReader
        let output: AVAssetReaderTrackOutput
        let orientation: CGImagePropertyOrientation
    }

    private func openVideo() async throws -> Source {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw PoseProviderError.unreadableVideo(url)
        }
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw PoseProviderError.unreadableVideo(url)
        }
        let transform = try await track.load(.preferredTransform)

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw PoseProviderError.unreadableVideo(url) }
        reader.add(output)
        guard reader.startReading() else { throw PoseProviderError.unreadableVideo(url) }
        return Source(
            reader: reader,
            output: output,
            orientation: CGImagePropertyOrientation(preferredTransform: transform)
        )
    }

    private func read(_ source: Source) async {
        let clock = ContinuousClock()
        // Playback begins with the first image: a slow decoder start must not make all images late.
        var first: (timestamp: TimeInterval, shownAt: ContinuousClock.Instant)?

        while !Task.isCancelled, let sample = source.output.copyNextSampleBuffer() {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let seconds = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard seconds.isFinite else { continue }
            let origin = first ?? (seconds, clock.now)
            first = origin
            let timestamp = seconds - origin.timestamp

            if realTime {
                let due = origin.shownAt + .seconds(timestamp)
                if clock.now - due > Self.maximumLag { continue }
                // Throws only on cancellation, which the check below handles.
                try? await clock.sleep(until: due)
            }

            let image = PoseImage(
                pixelBuffer: pixelBuffer,
                orientation: source.orientation,
                timestamp: timestamp,
                mirrored: false
            )
            let pose: PoseFrame?
            do {
                pose = try await detector(image)
            } catch {
                // An image Vision cannot process is skipped, like a dropped camera frame.
                continue
            }
            guard !Task.isCancelled else { break }
            aspectRatio.value = image.aspectRatio
            continuation.yield(pose ?? PoseFrame(timestamp: timestamp, joints: [:]))
        }

        source.reader.cancelReading()
        if !Task.isCancelled { finish() }
    }
}
#endif
