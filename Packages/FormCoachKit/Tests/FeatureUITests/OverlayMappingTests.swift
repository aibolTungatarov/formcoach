import CoreGraphics
import FormEngine
import PoseKit
import Testing
@testable import FeatureUI

@Suite("Pose point -> view point")
struct OverlayMappingTests {
    private func isClose(_ a: CGPoint, _ x: Double, _ y: Double) -> Bool {
        abs(a.x - x) < 1e-6 && abs(a.y - y) < 1e-6
    }

    @Test("Without an image aspect ratio points are stretched over the view")
    func stretch() {
        let mapping = OverlayMapping(viewSize: CGSize(width: 200, height: 400))
        #expect(isClose(mapping.viewPoint(Point2D(x: 0, y: 0)), 0, 0))
        #expect(isClose(mapping.viewPoint(Point2D(x: 0.25, y: 0.5)), 50, 200))
        #expect(isClose(mapping.viewPoint(Point2D(x: 1, y: 1)), 200, 400))
    }

    @Test("A portrait image in a narrower view is cropped at the sides")
    func portraitFill() {
        // 9:16 at height 800 is 450 wide: 25 points are cut off on each side.
        let mapping = OverlayMapping(imageAspectRatio: 9.0 / 16, viewSize: CGSize(width: 400, height: 800))
        #expect(isClose(mapping.viewPoint(Point2D(x: 0.5, y: 0.5)), 200, 400))
        #expect(isClose(mapping.viewPoint(Point2D(x: 0, y: 0)), -25, 0))
        #expect(isClose(mapping.viewPoint(Point2D(x: 1, y: 1)), 425, 800))
    }

    @Test("A landscape image in a wider view is cropped at the top and bottom")
    func landscapeFill() {
        // 16:9 at width 800 is 450 high: 25 points are cut off above and below.
        let mapping = OverlayMapping(imageAspectRatio: 16.0 / 9, viewSize: CGSize(width: 800, height: 400))
        #expect(isClose(mapping.viewPoint(Point2D(x: 0.5, y: 0.5)), 400, 200))
        #expect(isClose(mapping.viewPoint(Point2D(x: 0, y: 0)), 0, -25))
        #expect(isClose(mapping.viewPoint(Point2D(x: 1, y: 1)), 800, 425))
    }

    @Test("A landscape image in a portrait view keeps its proportions")
    func landscapeImageInPortraitView() {
        let mapping = OverlayMapping(imageAspectRatio: 2, viewSize: CGSize(width: 400, height: 800))
        #expect(mapping.imageRect == CGRect(x: -600, y: 0, width: 1600, height: 800))
    }

    @Test("Invalid aspect ratios fall back to stretching", arguments: [0, -1, Double.nan, .infinity])
    func invalidRatio(_ ratio: Double) {
        let size = CGSize(width: 200, height: 400)
        #expect(OverlayMapping(imageAspectRatio: ratio, viewSize: size) == OverlayMapping(viewSize: size))
    }

    @Test("Front camera: a point is mirrored exactly once between Vision and the screen")
    func mirroredOnce() {
        let size = CGSize(width: 400, height: 800)
        let ratio = 9.0 / 16
        let mapping = OverlayMapping(imageAspectRatio: ratio, viewSize: size)
        // Where the camera image shows the point (left of the center, near the top)...
        let back = mapping.viewPoint(PoseCoordinates.topLeftNormalized(visionX: 0.3, visionY: 0.9))
        // ...and where a preview flipped around its vertical center line shows it.
        let front = mapping.viewPoint(PoseCoordinates.topLeftNormalized(visionX: 0.3, visionY: 0.9, mirrored: true))
        #expect(isClose(back, 450 * 0.3 - 25, 80))
        #expect(isClose(front, size.width - back.x, back.y))
    }
}
