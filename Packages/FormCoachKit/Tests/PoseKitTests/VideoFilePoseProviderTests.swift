import AVFoundation
import FormEngine
import Foundation
import ImageIO
import Synchronization
import Testing
@testable import PoseKit

@Suite("Video file provider", .timeLimit(.minutes(1)))
struct VideoFilePoseProviderTests {
    /// Vision is unreliable in the simulator, so these tests check everything around it.
    private static let emptyDetector: VideoFilePoseProvider.Detector = { image in
        PoseFrame(timestamp: image.timestamp, joints: [
            .nose: JointPoint(location: Point2D(x: 0.5, y: 0.5), confidence: 1)
        ])
    }

    @Test("A missing file throws and finishes the stream")
    func missingFile() async {
        let url = URL(filePath: "/nonexistent/video.mov")
        let provider = VideoFilePoseProvider(url: url)
        await #expect(throws: PoseProviderError.unreadableVideo(url)) { try await provider.start() }
        #expect(await collect(provider).isEmpty)
    }

    @Test("A file that is not a video throws")
    func notAVideo() async throws {
        let url = temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("not a video".utf8).write(to: url)
        let provider = VideoFilePoseProvider(url: url)
        await #expect(throws: PoseProviderError.unreadableVideo(url)) { try await provider.start() }
    }

    @Test("Every image is processed with its presentation time, then the stream finishes")
    func readsAllFrames() async throws {
        let url = try await makeVideo(frameCount: 10)
        defer { try? FileManager.default.removeItem(at: url) }
        let provider = VideoFilePoseProvider(url: url, realTime: false, detector: Self.emptyDetector)
        #expect(provider.imageAspectRatio == nil)
        try await provider.start()
        let frames = await collect(provider)
        #expect(frames.count == 10)
        for (index, frame) in frames.enumerated() {
            #expect(abs(frame.timestamp - Double(index) / 10) < 0.001)
        }
        #expect(provider.imageAspectRatio == 2)
    }

    @Test("A rotated track gives a portrait image with the matching orientation")
    func honoursPreferredTransform() async throws {
        let url = try await makeVideo(frameCount: 2, transform: CGAffineTransform(rotationAngle: .pi / 2))
        defer { try? FileManager.default.removeItem(at: url) }
        let orientations = OrientationLog()
        let provider = VideoFilePoseProvider(url: url, realTime: false) { image in
            orientations.append(image.orientation)
            return nil
        }
        try await provider.start()
        let frames = await collect(provider)
        #expect(orientations.values == [.right, .right])
        #expect(provider.imageAspectRatio == 0.5)
        // Nobody was detected: the frames are still delivered, without joints.
        #expect(frames.map(\.joints.isEmpty) == [true, true])
    }

    @Test("Real time playback takes as long as the video")
    func realTimePacing() async throws {
        let url = try await makeVideo(frameCount: 6)
        defer { try? FileManager.default.removeItem(at: url) }
        let provider = VideoFilePoseProvider(url: url, realTime: true, detector: Self.emptyDetector)
        let start = ContinuousClock.now
        try await provider.start()
        let frames = await collect(provider)
        #expect(!frames.isEmpty)
        // The last of six images at 10 fps is due after 0.5 s. A loaded machine may skip it.
        let lastTimestamp = try #require(frames.last?.timestamp)
        #expect(ContinuousClock.now - start >= .seconds(lastTimestamp))
    }

    @Test("Stopping ends a running playback early")
    func stopFinishesStream() async throws {
        let url = try await makeVideo(frameCount: 50)
        defer { try? FileManager.default.removeItem(at: url) }
        let provider = VideoFilePoseProvider(url: url, realTime: true, detector: Self.emptyDetector)
        try await provider.start()
        var count = 0
        for await _ in provider.frames {
            count += 1
            if count == 1 { await provider.stop() }
        }
        #expect(count < 50)
    }

    @Test("Track transforms map to image orientations", arguments: [
        (CGAffineTransform.identity, CGImagePropertyOrientation.up),
        (CGAffineTransform(rotationAngle: .pi / 2), .right),
        (CGAffineTransform(rotationAngle: .pi), .down),
        (CGAffineTransform(rotationAngle: -.pi / 2), .left),
        (CGAffineTransform(scaleX: -1, y: 1), .upMirrored),
        (CGAffineTransform(scaleX: 1, y: -1), .downMirrored),
    ] as [(CGAffineTransform, CGImagePropertyOrientation)])
    func orientation(_ transform: CGAffineTransform, _ expected: CGImagePropertyOrientation) {
        #expect(CGImagePropertyOrientation(preferredTransform: transform) == expected)
    }

    // MARK: - Helpers

    private final class OrientationLog: Sendable {
        private let storage = Mutex<[CGImagePropertyOrientation]>([])
        var values: [CGImagePropertyOrientation] { storage.withLock { $0 } }
        func append(_ value: CGImagePropertyOrientation) { storage.withLock { $0.append(value) } }
    }

    private func collect(_ provider: VideoFilePoseProvider) async -> [PoseFrame] {
        var frames: [PoseFrame] = []
        for await frame in provider.frames { frames.append(frame) }
        return frames
    }

    private func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
    }

    /// Writes a gray 320x160 video at 10 fps.
    private func makeVideo(frameCount: Int, transform: CGAffineTransform = .identity) async throws -> URL {
        let url = temporaryURL()
        let width = 320, height = 160
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        input.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        try #require(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for index in 0..<frameCount {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(index % 255), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            try #require(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        try #require(writer.status == .completed)
        return url
    }
}
