import Foundation
import FormEngine
import PoseKit

/// Replays a synthetic athlete when there is no camera, e.g. in the simulator.
///
/// It only produces poses: reps and mistakes are found by the real analyzers. Every third rep
/// is done badly, so that the feedback is visible too.
actor DemoPoseProvider: PoseProvider {
    /// The poses are laid out as if filmed by an iPhone in portrait.
    static let aspectRatio = 9.0 / 16
    static let repDuration: TimeInterval = 2.6
    /// The athlete first holds the start pose, long enough for the countdown before a set.
    static let startPoseDuration: TimeInterval = 4.5
    private static let framesPerSecond = 30

    nonisolated let exercise: Exercise
    nonisolated let frames: AsyncStream<PoseFrame>
    nonisolated var imageAspectRatio: Double? { Self.aspectRatio }

    private let continuation: AsyncStream<PoseFrame>.Continuation
    private var playback: Task<Void, Never>?

    init(exercise: Exercise) {
        self.exercise = exercise
        // Unlike a camera, the demo must not lose frames: a stall on a busy Mac would otherwise swallow
        // the start pose, and the set would never begin.
        let (stream, continuation) = AsyncStream.makeStream(
            of: PoseFrame.self, bufferingPolicy: .bufferingNewest(5 * Self.framesPerSecond)
        )
        self.frames = stream
        self.continuation = continuation
    }

    deinit {
        playback?.cancel()
        continuation.finish()
    }

    func start() async throws {
        guard playback == nil else { return }
        playback = Task { [exercise, continuation] in
            let clock = ContinuousClock()
            let startedAt = clock.now
            var index = 0
            while !Task.isCancelled {
                let time = Double(index) / Double(Self.framesPerSecond)
                // Throws only on cancellation, which ends the loop.
                try? await clock.sleep(until: startedAt + .seconds(time))
                var frame = Self.frame(for: exercise, at: max(0, time - Self.startPoseDuration))
                frame.timestamp = time
                continuation.yield(frame)
                index += 1
            }
        }
    }

    func stop() async {
        playback?.cancel()
        playback = nil
    }

    // MARK: - Poses

    /// The demo pose `time` seconds after the start.
    static func frame(for exercise: Exercise, at time: TimeInterval) -> PoseFrame {
        let rep = Int(time / repDuration)
        let phase = time.truncatingRemainder(dividingBy: repDuration) / repDuration
        // Smooth depth 0 -> 1 -> 0.
        let depth = (1 - cos(2 * Double.pi * phase)) / 2
        let isBadRep = rep % 3 == 1
        let joints = switch exercise {
        case .squat: squat(depth: isBadRep ? depth * 0.6 : depth)
        case .pushUp: pushUp(depth: depth, sag: isBadRep ? depth : 0)
        case .lunge: lunge(depth: depth, extraLean: isBadRep ? depth : 0)
        }
        return PoseFrame(timestamp: time, joints: joints)
    }

    /// `DemoData`'s squat, which is drawn in a square image, moved into the portrait image.
    private static func squat(depth: Double) -> [Joint: JointPoint] {
        // The phase at which DemoData reaches this depth on the way down.
        let phase = acos(1 - 2 * min(max(depth, 0), 1)) / (2 * Double.pi)
        return DemoData.squatFrame(phase: phase).joints.mapValues { joint in
            let body = Point(x: (joint.location.x - 0.62) * 0.62, y: (0.88 - joint.location.y) * 0.62)
            return JointPoint(location: body.inImage(floor: 0.65), confidence: joint.confidence)
        }
    }

    /// A side-view push-up: feet and hands stay on the floor, the body turns around the ankles.
    /// `sag` 0...1 lowers the hips out of the straight line.
    private static func pushUp(depth: Double, sag: Double) -> [Joint: JointPoint] {
        let bodyLength = 0.31, armSegment = 0.0633
        let ankle = Point(x: -0.195, y: 0.017)
        func shoulder(pitch: Double) -> Point {
            ankle + Point(x: cos(pitch), y: sin(pitch)) * bodyLength
        }
        let topPitch = radians(20.5), bottomPitch = radians(10.5)
        let pitch = topPitch + (bottomPitch - topPitch) * depth
        let wrist = Point(x: shoulder(pitch: topPitch).x, y: 0)
        let shoulder = shoulder(pitch: pitch)
        let elbow = bend(from: shoulder, to: wrist, first: armSegment, second: armSegment, side: -1)

        let along = Point(x: cos(pitch), y: sin(pitch))
        let down = Point(x: along.y, y: -along.x)
        let hip = ankle + along * (bodyLength * 0.57) + down * (0.039 * sag)
        let knee = ankle + along * (bodyLength * 0.28) + down * (0.019 * sag)
        let neck = shoulder + along * 0.017
        let head = shoulder + along * 0.06
        return skeleton(
            floor: 0.55, head: head, faceDirection: down * 0.6 + along * 0.4, neck: neck,
            shoulder: shoulder, elbow: elbow, wrist: wrist, hip: hip,
            nearLeg: (knee: knee, ankle: ankle), farLeg: (knee: knee, ankle: ankle)
        )
    }

    /// A side-view split lunge: the feet stay in place, the hips go straight down.
    /// `extraLean` 0...1 tips the torso forward.
    private static func lunge(depth: Double, extraLean: Double) -> [Joint: JointPoint] {
        let legSegment = 0.15, torso = 0.19, halfStance = 0.1
        let topHeight = 0.28, bottomHeight = 0.185
        let hip = Point(x: 0, y: topHeight + (bottomHeight - topHeight) * depth)
        let frontAnkle = Point(x: halfStance, y: 0)
        // The back heel rises as the knee drops.
        let backAnkle = Point(x: -halfStance, y: 0.025 * depth)
        let frontKnee = bend(from: hip, to: frontAnkle, first: legSegment, second: legSegment, side: 1)
        let backKnee = bend(from: hip, to: backAnkle, first: legSegment, second: legSegment, side: 1)

        let lean = radians(5 + 7 * depth + 32 * extraLean)
        let up = Point(x: sin(lean), y: cos(lean))
        let shoulder = hip + up * torso
        // Hands on the hips.
        let elbow = shoulder + Point(x: -0.05, y: -0.085)
        return skeleton(
            floor: 0.65, head: shoulder + up * 0.06, faceDirection: Point(x: 1, y: 0), neck: shoulder + up * 0.015,
            shoulder: shoulder, elbow: elbow, wrist: hip + Point(x: 0.015, y: 0.02), hip: hip,
            nearLeg: (knee: frontKnee, ankle: frontAnkle), farLeg: (knee: backKnee, ankle: backAnkle)
        )
    }

    /// Builds both body sides from a side view. The far side is slightly offset and less
    /// confident, like a real detection.
    private static func skeleton(
        floor: Double, head: Point, faceDirection: Point, neck: Point,
        shoulder: Point, elbow: Point, wrist: Point, hip: Point,
        nearLeg: (knee: Point, ankle: Point), farLeg: (knee: Point, ankle: Point)
    ) -> [Joint: JointPoint] {
        var joints: [Joint: JointPoint] = [:]
        func set(_ joint: Joint, _ point: Point, confidence: Double = 0.9) {
            joints[joint] = JointPoint(location: point.inImage(floor: floor), confidence: confidence)
        }
        func pair(_ near: Joint, _ far: Joint, _ point: Point, far farPoint: Point? = nil) {
            set(near, point)
            set(far, (farPoint ?? point) + Point(x: -0.009, y: 0.003), confidence: 0.55)
        }
        set(.nose, head + faceDirection * 0.022)
        pair(.leftEye, .rightEye, head + faceDirection * 0.016 + Point(x: 0, y: 0.006))
        pair(.leftEar, .rightEar, head)
        set(.neck, neck)
        pair(.leftShoulder, .rightShoulder, shoulder)
        pair(.leftElbow, .rightElbow, elbow)
        pair(.leftWrist, .rightWrist, wrist)
        set(.root, hip)
        pair(.leftHip, .rightHip, hip)
        pair(.leftKnee, .rightKnee, nearLeg.knee, far: farLeg.knee)
        pair(.leftAnkle, .rightAnkle, nearLeg.ankle, far: farLeg.ankle)
        return joints
    }

    // MARK: - Geometry

    /// A point of the demo body: y is up from the floor, and both axes are measured in image heights.
    private struct Point {
        var x: Double
        var y: Double

        static func + (a: Point, b: Point) -> Point { Point(x: a.x + b.x, y: a.y + b.y) }
        static func * (a: Point, k: Double) -> Point { Point(x: a.x * k, y: a.y * k) }

        /// Normalized image coordinates, with the floor at height `floor` of the image.
        func inImage(floor: Double) -> Point2D {
            Point2D(x: 0.5 + x / DemoPoseProvider.aspectRatio, y: floor - y)
        }
    }

    /// The middle joint of a two-segment limb. `side` (1 or -1) picks the direction it bends to:
    /// 1 bends a limb that points down towards +x.
    private static func bend(from a: Point, to b: Point, first: Double, second: Double, side: Double) -> Point {
        let dx = b.x - a.x, dy = b.y - a.y
        let distance = max((dx * dx + dy * dy).squareRoot(), 1e-6)
        let along = (first * first - second * second + distance * distance) / (2 * distance)
        let offset = max(first * first - along * along, 0).squareRoot() * side
        return Point(
            x: a.x + (dx * along - dy * offset) / distance,
            y: a.y + (dy * along + dx * offset) / distance
        )
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
}
