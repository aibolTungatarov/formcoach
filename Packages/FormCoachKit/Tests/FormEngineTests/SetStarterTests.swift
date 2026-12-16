import Foundation
import Testing
@testable import FormEngine

@Suite("Set starter")
struct SetStarterTests {
    private typealias Event = SetStarter.Event

    /// Feeds frames at 30 fps for a time range and returns the events with their times.
    private func feed(
        _ starter: inout SetStarter, _ range: Range<Double>, _ pose: (TimeInterval) -> PoseFrame
    ) -> [(time: Double, event: Event)] {
        stride(from: range.lowerBound, to: range.upperBound, by: 1.0 / 30).flatMap { time in
            starter.process(pose(time), aspectRatio: 1).map { (time, $0) }
        }
    }

    private func standing(_ time: TimeInterval) -> PoseFrame {
        SyntheticPose.sideSquat(kneeAngle: 175, torsoLean: 5, timestamp: time)
    }

    private func crouching(_ time: TimeInterval) -> PoseFrame {
        SyntheticPose.sideSquat(kneeAngle: 90, timestamp: time)
    }

    private func nobody(_ time: TimeInterval) -> PoseFrame { PoseFrame(timestamp: time, joints: [:]) }

    @Test func countsDownAndStarts() {
        var starter = SetStarter(exercise: .squat)
        let events = feed(&starter, 10..<15, standing)
        #expect(events.map(\.event) == [.countdown(3), .countdown(2), .countdown(1), .started])
        for (event, expected) in zip(events, [10.5, 11.5, 12.5, 13.5]) {
            #expect(abs(event.time - expected) < 0.05)
        }
        #expect(starter.state == .started)
    }

    @Test func aShortGlitchKeepsTheCountdown() {
        var starter = SetStarter(exercise: .squat)
        var events = feed(&starter, 0..<2, standing)
        events += feed(&starter, 2..<2.3, nobody)
        events += feed(&starter, 2.3..<4, standing)
        #expect(events.map(\.event) == [.countdown(3), .countdown(2), .countdown(1), .started])
    }

    @Test func leavingThePoseRestartsTheCountdown() {
        var starter = SetStarter(exercise: .squat)
        _ = feed(&starter, 0..<2, standing)
        #expect(starter.state == .countdown(2))
        _ = feed(&starter, 2..<3, crouching)
        #expect(starter.state == .notInStartPose)
        let events = feed(&starter, 3..<7, standing)
        #expect(events.map(\.event) == [.countdown(3), .countdown(2), .countdown(1), .started])
    }

    @Test func passingThroughThePoseDoesNotStartTheCountdown() {
        var starter = SetStarter(exercise: .squat)
        let events = feed(&starter, 0..<0.3, standing) + feed(&starter, 0.3..<1.5, crouching)
        #expect(events.isEmpty)
    }

    @Test func guidanceIsDelayedAndRepeatedRarely() {
        var starter = SetStarter(exercise: .squat)
        let events = feed(&starter, 0..<15, nobody)
        #expect(events.map(\.event) == [.askToStepIntoFrame, .askToStepIntoFrame])
        #expect(abs(events[0].time - 3) < 0.05)
        #expect(abs(events[1].time - 13) < 0.05)
        // A new problem gets its own delay.
        let pose = feed(&starter, 15..<19, crouching)
        #expect(pose.map(\.event) == [.askForStartPose])
        #expect(abs(pose[0].time - 18) < 0.05)
    }

    @Test func reportsHowMuchOfTheBodyIsVisible() {
        var starter = SetStarter(exercise: .squat)
        var frame = standing(0)
        frame.joints[.rightAnkle] = nil
        _ = starter.process(frame, aspectRatio: 1)
        #expect(starter.state == .notInFrame(visibleJoints: 3, requiredJoints: 4))
    }

    @Test func aJointAtTheEdgeIsCutOff() {
        var starter = SetStarter(exercise: .squat)
        var frame = standing(0)
        frame.joints[.rightAnkle]?.location.y = 0.999
        _ = starter.process(frame, aspectRatio: 1)
        #expect(starter.state == .notInFrame(visibleJoints: 3, requiredJoints: 4))
    }

    @Test func pushUpNeedsStraightArms() {
        var starter = SetStarter(exercise: .pushUp)
        _ = feed(&starter, 0..<1) { SyntheticPose.pushUp(elbowAngle: 90, timestamp: $0) }
        #expect(starter.state == .notInStartPose)
        _ = feed(&starter, 1..<5) { SyntheticPose.pushUp(elbowAngle: 170, timestamp: $0) }
        #expect(starter.state == .started)
    }

    @Test func standingWithStraightArmsIsNotAPushUp() {
        var starter = SetStarter(exercise: .pushUp)
        _ = feed(&starter, 0..<5) { time in
            var frame = standing(time)
            let shoulder = frame.joints[.rightShoulder]!.location
            for (joint, drop) in [(Joint.rightElbow, 0.12), (.rightWrist, 0.24)] {
                frame.joints[joint] = JointPoint(
                    location: Point2D(x: shoulder.x, y: shoulder.y + drop), confidence: 0.9
                )
            }
            return frame
        }
        #expect(starter.state == .notInStartPose)
    }

    @Test func resetStartsOver() {
        var starter = SetStarter(exercise: .squat)
        _ = feed(&starter, 0..<5, standing)
        starter.reset()
        #expect(starter.state == .notInFrame(visibleJoints: 0, requiredJoints: 4))
        #expect(feed(&starter, 0..<5, standing).count == 4)
    }
}
