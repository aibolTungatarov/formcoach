#if canImport(Vision)
import CoreVideo
import FormEngine
import Foundation
import ImageIO
import Vision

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

    static func detect(in image: PoseImage) async throws -> PoseFrame? {
        try await detect(
            in: image.pixelBuffer,
            orientation: image.orientation,
            timestamp: image.timestamp,
            mirrored: image.mirrored
        )
    }
}

/// One image on its way to the detector.
///
/// `@unchecked Sendable`: `CVPixelBuffer` is not Sendable because its memory can be written.
/// These buffers come from the capture output or the asset reader, which do not write to a buffer
/// again while it is retained, and the detector only reads them.
struct PoseImage: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
    /// How the stored pixels must be turned to be upright.
    let orientation: CGImagePropertyOrientation
    /// Seconds since the first image.
    let timestamp: TimeInterval
    /// `true` to flip the detected pose horizontally, to match a mirrored preview.
    let mirrored: Bool

    /// Width / height of the upright image.
    var aspectRatio: Double? {
        let width = Double(CVPixelBufferGetWidth(pixelBuffer))
        let height = Double(CVPixelBufferGetHeight(pixelBuffer))
        guard width > 0, height > 0 else { return nil }
        return orientation.swapsAxes ? height / width : width / height
    }
}

extension CGImagePropertyOrientation {
    /// `true` when the upright image is the stored one turned by a quarter turn.
    var swapsAxes: Bool {
        switch self {
        case .left, .leftMirrored, .right, .rightMirrored: true
        default: false
        }
    }

    /// The orientation equivalent to a video track's `preferredTransform`, which maps stored
    /// pixels (y down) to the upright image. Anything but quarter turns and flips is treated as `.up`.
    init(preferredTransform t: CGAffineTransform) {
        func sign(_ value: CGFloat) -> Int { abs(value) < 0.5 ? 0 : (value > 0 ? 1 : -1) }
        switch (sign(t.a), sign(t.b), sign(t.c), sign(t.d)) {
        case (0, 1, -1, 0): self = .right
        case (-1, 0, 0, -1): self = .down
        case (0, -1, 1, 0): self = .left
        case (-1, 0, 0, 1): self = .upMirrored
        case (1, 0, 0, -1): self = .downMirrored
        case (0, 1, 1, 0): self = .leftMirrored
        case (0, -1, -1, 0): self = .rightMirrored
        default: self = .up
        }
    }
}
#endif
