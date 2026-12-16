import ExerciseTraining
import FormEngine
import Foundation
import Testing
@testable import ExerciseML

@Suite("Pose window features")
struct PoseWindowFeaturesTests {
    private let recording = SyntheticDataset.recordings(.validation, subject: 0)[0]
    private var window: [PoseFrame] { recording.frames.filter { $0.timestamp <= 3 } }

    private func features(_ frames: [PoseFrame], aspectRatio: Double? = nil) throws -> [Double] {
        try #require(PoseWindowFeatures(frames, aspectRatio: aspectRatio ?? recording.aspectRatio)).values
    }

    private func expectEqual(_ a: [Double], _ b: [Double]) {
        #expect(a.count == b.count)
        for (name, pair) in zip(PoseWindowFeatures.names, zip(a, b)) {
            #expect(abs(pair.0 - pair.1) < 1e-6, "\(name)")
        }
    }

    private func moved(_ frames: [PoseFrame], _ change: (Point2D) -> Point2D) -> [PoseFrame] {
        frames.map { frame in
            PoseFrame(timestamp: frame.timestamp, joints: frame.joints.mapValues {
                JointPoint(location: change($0.location), confidence: $0.confidence)
            })
        }
    }

    @Test func everyValueHasAName() throws {
        #expect(try features(window).count == PoseWindowFeatures.names.count)
        #expect(Set(PoseWindowFeatures.names).count == PoseWindowFeatures.names.count)
    }

    @Test func facingTheOtherWayChangesNothing() throws {
        try expectEqual(features(window), features(moved(window) { Point2D(x: 1 - $0.x, y: $0.y) }))
    }

    @Test func distanceAndPlaceInThePictureChangeNothing() throws {
        try expectEqual(features(window), features(moved(window) { Point2D(x: $0.x * 0.5 + 0.3, y: $0.y * 0.5 + 0.1) }))
    }

    @Test func swappedBodySidesChangeNothing() throws {
        let swapped = window.map { frame in
            let joints = frame.joints.map { joint, point in
                let name = joint.rawValue
                let other = name.hasPrefix("left") ? "right" + name.dropFirst(4)
                    : name.hasPrefix("right") ? "left" + name.dropFirst(5) : name
                return (Joint(rawValue: other)!, point)
            }
            return PoseFrame(timestamp: frame.timestamp, joints: Dictionary(uniqueKeysWithValues: joints))
        }
        try expectEqual(features(window), features(swapped))
    }

    @Test func hiddenAnklesAreMarkedAsMissing() throws {
        let frames = window.map { frame in
            var frame = frame
            frame.joints[.leftAnkle] = nil
            frame.joints[.rightAnkle] = nil
            return frame
        }
        let values = Dictionary(uniqueKeysWithValues: zip(PoseWindowFeatures.names, try features(frames)))
        #expect(values["bentKnee_low"] == PoseWindowFeatures.missing)
        #expect(values["hipHeight_mid"] == PoseWindowFeatures.missing)
        #expect(values["torsoTilt_mid"] != PoseWindowFeatures.missing)
    }

    @Test func nothingWithoutABody() {
        let empty = (0..<90).map { PoseFrame(timestamp: Double($0) / 30, joints: [:]) }
        #expect(PoseWindowFeatures(empty, aspectRatio: 1) == nil)
        #expect(PoseWindowFeatures(Array(window.prefix(5)), aspectRatio: 1) == nil)
        #expect(PoseWindowFeatures([], aspectRatio: 1) == nil)
    }
}
