import Foundation
@testable import FormEngine

/// Builds synthetic skeletons for tests. All coordinates are normalized, aspect ratio 1.
enum SyntheticPose {
    static let segment = 0.2
    static let torso = 0.3

    /// Side-view squat skeleton facing +x with the given knee angle and torso lean (degrees).
    /// The right side is clearly visible; the left side is occluded (low confidence).
    static func sideSquat(
        kneeAngle: Double,
        torsoLean: Double = 20,
        timestamp: TimeInterval,
        confidence: Double = 0.9
    ) -> PoseFrame {
        let p = sideLeg(kneeAngle: kneeAngle, torsoLean: torsoLean)
        var joints: [Joint: JointPoint] = [
            .rightAnkle: JointPoint(location: p.ankle, confidence: confidence),
            .rightKnee: JointPoint(location: p.knee, confidence: confidence),
            .rightHip: JointPoint(location: p.hip, confidence: confidence),
            .rightShoulder: JointPoint(location: p.shoulder, confidence: confidence),
        ]
        // Occluded far side: present but below the default confidence threshold.
        joints[.leftAnkle] = JointPoint(location: Point2D(x: p.ankle.x + 0.3, y: p.ankle.y), confidence: 0.1)
        joints[.leftKnee] = JointPoint(location: Point2D(x: p.knee.x - 0.2, y: p.knee.y), confidence: 0.1)
        joints[.leftHip] = JointPoint(location: p.hip, confidence: 0.1)
        return PoseFrame(timestamp: timestamp, joints: joints)
    }

    /// Positions of a side-view leg and torso for a knee angle.
    static func sideLeg(kneeAngle: Double, torsoLean: Double)
        -> (ankle: Point2D, knee: Point2D, hip: Point2D, shoulder: Point2D)
    {
        // Shin and thigh each tilt (180 - angle) / 2 from vertical, in opposite directions.
        let s = Geometry.radians((180 - kneeAngle) / 2)
        let lean = Geometry.radians(torsoLean)
        let ankle = Point2D(x: 0.5, y: 0.9)
        let knee = Point2D(x: ankle.x + segment * sin(s), y: ankle.y - segment * cos(s))
        let hip = Point2D(x: knee.x - segment * sin(s), y: knee.y - segment * cos(s))
        let shoulder = Point2D(x: hip.x + torso * sin(lean), y: hip.y - torso * cos(lean))
        return (ankle, knee, hip, shoulder)
    }

    /// Front-view legs; `kneeSpread` is the horizontal distance between the knees.
    static func frontLegs(kneeSpread: Double, timestamp: TimeInterval) -> PoseFrame {
        let c = 0.9
        let joints: [Joint: JointPoint] = [
            .leftShoulder: JointPoint(location: Point2D(x: 0.4, y: 0.2), confidence: c),
            .rightShoulder: JointPoint(location: Point2D(x: 0.6, y: 0.2), confidence: c),
            .leftHip: JointPoint(location: Point2D(x: 0.42, y: 0.5), confidence: c),
            .rightHip: JointPoint(location: Point2D(x: 0.58, y: 0.5), confidence: c),
            .leftKnee: JointPoint(location: Point2D(x: 0.5 - kneeSpread / 2, y: 0.7), confidence: c),
            .rightKnee: JointPoint(location: Point2D(x: 0.5 + kneeSpread / 2, y: 0.7), confidence: c),
            .leftAnkle: JointPoint(location: Point2D(x: 0.4, y: 0.9), confidence: c),
            .rightAnkle: JointPoint(location: Point2D(x: 0.6, y: 0.9), confidence: c),
        ]
        return PoseFrame(timestamp: timestamp, joints: joints)
    }

    /// Side-view push-up: body roughly horizontal, `hipOffset` > 0 moves the hip down (sag).
    static func pushUp(elbowAngle: Double, hipOffset: Double = 0, timestamp: TimeInterval) -> PoseFrame {
        let c = 0.9
        let shoulder = Point2D(x: 0.3, y: 0.5)
        let ankle = Point2D(x: 0.8, y: 0.5)
        let hip = Point2D(x: 0.55, y: 0.5 + hipOffset)
        let a = Geometry.radians((180 - elbowAngle) / 2)
        let arm = 0.12
        let elbow = Point2D(x: shoulder.x - arm * sin(a), y: shoulder.y + arm * cos(a))
        let wrist = Point2D(x: elbow.x + arm * sin(a), y: elbow.y + arm * cos(a))
        let joints: [Joint: JointPoint] = [
            .leftShoulder: JointPoint(location: shoulder, confidence: c),
            .leftElbow: JointPoint(location: elbow, confidence: c),
            .leftWrist: JointPoint(location: wrist, confidence: c),
            .leftHip: JointPoint(location: hip, confidence: c),
            .leftAnkle: JointPoint(location: ankle, confidence: c),
        ]
        return PoseFrame(timestamp: timestamp, joints: joints)
    }

    /// Metric samples for `reps` smooth reps: `top` -> `bottom` -> `top`, each `period` seconds,
    /// followed by `tail` seconds at the top.
    static func repSeries(
        reps: Int,
        top: Double = 175,
        bottom: Double,
        period: TimeInterval = 2,
        fps: Double = 30,
        tail: TimeInterval = 0.5
    ) -> [(time: TimeInterval, value: Double)] {
        let total = Double(reps) * period + tail
        let count = Int((total * fps).rounded())
        return (0...count).map { (i: Int) -> (time: TimeInterval, value: Double) in
            let t = Double(i) / fps
            guard t < Double(reps) * period else { return (time: t, value: top) }
            let phase = (1 - cos(2 * Double.pi * t / period)) / 2  // 0 at top, 1 at bottom
            return (time: t, value: top - (top - bottom) * phase)
        }
    }

    static func squatFrames(reps: Int, bottom: Double, torsoLean: Double = 20) -> [PoseFrame] {
        repSeries(reps: reps, bottom: bottom).map {
            sideSquat(kneeAngle: $0.value, torsoLean: torsoLean, timestamp: $0.time)
        }
    }
}

/// Runs frames through an analyzer and collects all events.
func run<A: ExerciseAnalyzer>(_ analyzer: inout A, _ frames: [PoseFrame]) -> [FormEvent] {
    var events: [FormEvent] = []
    for frame in frames {
        events += analyzer.process(frame)
    }
    return events
}

func completedReps(_ events: [FormEvent]) -> [RepResult] {
    var results: [RepResult] = []
    for event in events {
        if case .repCompleted(let result) = event {
            results.append(result)
        }
    }
    return results
}

func issues(_ events: [FormEvent]) -> [FormIssue] {
    var found: [FormIssue] = []
    for event in events {
        if case .issue(let issue) = event {
            found.append(issue)
        }
    }
    return found
}
