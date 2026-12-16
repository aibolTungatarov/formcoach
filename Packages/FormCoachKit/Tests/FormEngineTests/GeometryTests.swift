import Foundation
import Testing
@testable import FormEngine

@Suite struct GeometryTests {
    @Test func rightAngleIs90() throws {
        let angle = try #require(Geometry.angle(Point2D(x: 1, y: 0), vertex: Point2D(x: 0, y: 0), Point2D(x: 0, y: 1)))
        #expect(abs(angle - 90) < 1e-9)
    }

    @Test func straightLineIs180() throws {
        let angle = try #require(Geometry.angle(Point2D(x: 0, y: 0), vertex: Point2D(x: 0.5, y: 0.5), Point2D(x: 1, y: 1)))
        #expect(abs(angle - 180) < 1e-9)
    }

    @Test func coincidentRaysAreZero() throws {
        let angle = try #require(Geometry.angle(Point2D(x: 1, y: 1), vertex: Point2D(x: 0, y: 0), Point2D(x: 2, y: 2)))
        #expect(abs(angle) < 1e-6)
    }

    @Test(arguments: [30.0, 45.0, 60.0, 120.0, 150.0])
    func knownAngles(degrees: Double) throws {
        let r = Geometry.radians(degrees)
        let angle = try #require(Geometry.angle(Point2D(x: 1, y: 0), vertex: Point2D(x: 0, y: 0), Point2D(x: cos(r), y: sin(r))))
        #expect(abs(angle - degrees) < 1e-9)
    }

    @Test func degenerateAngleIsNil() {
        let p = Point2D(x: 0.3, y: 0.3)
        #expect(Geometry.angle(p, vertex: p, Point2D(x: 1, y: 1)) == nil)
    }

    @Test func aspectRatioScalesX() throws {
        let a = Point2D(x: 0.5, y: 0), v = Point2D(x: 0, y: 0), c = Point2D(x: 0.5, y: 1)
        let square = try #require(Geometry.angle(a, vertex: v, c))
        let wide = try #require(Geometry.angle(a, vertex: v, c, aspectRatio: 2))
        #expect(abs(square - Geometry.degrees(atan2(1, 0.5))) < 1e-9)
        #expect(abs(wide - 45) < 1e-9)
        #expect(abs(Geometry.distance(v, a, aspectRatio: 2) - 1) < 1e-12)
    }

    @Test func distanceAndMidpoint() {
        #expect(abs(Geometry.distance(Point2D(x: 0, y: 0), Point2D(x: 0.3, y: 0.4)) - 0.5) < 1e-12)
        #expect(Geometry.midpoint(Point2D(x: 0, y: 0), Point2D(x: 1, y: 0.5)) == Point2D(x: 0.5, y: 0.25))
    }

    @Test func angleFromVertical() throws {
        let hip = Point2D(x: 0.5, y: 0.5)
        let upright = try #require(Geometry.angleFromVertical(from: hip, to: Point2D(x: 0.5, y: 0.2)))
        let leaning = try #require(Geometry.angleFromVertical(from: hip, to: Point2D(x: 0.8, y: 0.2)))
        let leaningBack = try #require(Geometry.angleFromVertical(from: hip, to: Point2D(x: 0.2, y: 0.2)))
        let flat = try #require(Geometry.angleFromVertical(from: hip, to: Point2D(x: 0.9, y: 0.5)))
        #expect(abs(upright) < 1e-9)
        #expect(abs(leaning - 45) < 1e-9)
        #expect(abs(leaningBack - 45) < 1e-9)
        #expect(abs(flat - 90) < 1e-9)
        #expect(Geometry.angleFromVertical(from: hip, to: hip) == nil)
    }

    @Test func syntheticSkeletonHasRequestedAngles() throws {
        for knee in stride(from: 60.0, through: 180.0, by: 15) {
            let leg = SyntheticPose.sideLeg(kneeAngle: knee, torsoLean: 35)
            let measured = try #require(Geometry.angle(leg.hip, vertex: leg.knee, leg.ankle))
            let lean = try #require(Geometry.angleFromVertical(from: leg.hip, to: leg.shoulder))
            #expect(abs(measured - knee) < 1e-6)
            #expect(abs(lean - 35) < 1e-6)
        }
    }
}
