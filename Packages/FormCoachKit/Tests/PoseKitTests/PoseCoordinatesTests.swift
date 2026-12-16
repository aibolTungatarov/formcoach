import FormEngine
import Testing
@testable import PoseKit

@Suite("Vision -> FormEngine coordinate conversion")
struct PoseCoordinatesTests {
    @Test("Bottom-left origin is flipped to top-left")
    func flipsY() {
        let p = PoseCoordinates.topLeftNormalized(visionX: 0.25, visionY: 0.8)
        #expect(abs(p.x - 0.25) < 1e-9)
        #expect(abs(p.y - 0.2) < 1e-9)
    }

    @Test("Corners map to corners", arguments: [
        (0.0, 0.0, 0.0, 1.0),
        (1.0, 0.0, 1.0, 1.0),
        (0.0, 1.0, 0.0, 0.0),
        (1.0, 1.0, 1.0, 0.0),
        (0.5, 0.5, 0.5, 0.5),
    ] as [(vx: Double, vy: Double, ex: Double, ey: Double)])
    func corners(_ c: (vx: Double, vy: Double, ex: Double, ey: Double)) {
        let p = PoseCoordinates.topLeftNormalized(visionX: c.vx, visionY: c.vy)
        #expect(p == Point2D(x: c.ex, y: c.ey))
    }

    @Test("Mirroring flips x for the front camera")
    func mirrored() {
        let p = PoseCoordinates.topLeftNormalized(visionX: 0.1, visionY: 0.3, mirrored: true)
        #expect(abs(p.x - 0.9) < 1e-9)
        #expect(abs(p.y - 0.7) < 1e-9)
    }

    @Test("Out-of-range and non-finite values are clamped")
    func clamps() {
        let p = PoseCoordinates.topLeftNormalized(visionX: 1.2, visionY: -0.5)
        #expect(p == Point2D(x: 1, y: 1))
        let q = PoseCoordinates.topLeftNormalized(visionX: .nan, visionY: .infinity)
        #expect(q.x == 0)
        #expect(q.y == 0)
    }

    @Test("Frame building drops zero-confidence joints and converts the rest")
    func buildsFrame() throws {
        let frame = PoseCoordinates.frame(
            timestamp: 1.5,
            visionJoints: [
                .leftKnee: (x: 0.4, y: 0.3, confidence: 0.9),
                .rightKnee: (x: 0.6, y: 0.3, confidence: 0),
            ]
        )
        #expect(frame.timestamp == 1.5)
        #expect(frame.joints.count == 1)
        #expect(frame.joints[.rightKnee] == nil)
        let knee = try #require(frame.joints[.leftKnee])
        #expect(knee.confidence == 0.9)
        #expect(abs(knee.location.x - 0.4) < 1e-9)
        #expect(abs(knee.location.y - 0.7) < 1e-9)
    }

    @Test("Minimum confidence threshold is respected")
    func threshold() {
        let frame = PoseCoordinates.frame(
            timestamp: 0,
            visionJoints: [.nose: (x: 0.5, y: 0.9, confidence: 0.2)],
            minimumConfidence: 0.3
        )
        #expect(frame.joints.isEmpty)
    }
}
