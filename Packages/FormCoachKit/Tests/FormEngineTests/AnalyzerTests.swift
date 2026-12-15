import Foundation
import Testing
@testable import FormEngine

@Suite struct SquatAnalyzerTests {
    @Test func deepSquatsAreClean() {
        var analyzer = SquatAnalyzer()
        let events = run(&analyzer, SyntheticPose.squatFrames(reps: 3, bottom: 80))
        let reps = completedReps(events)
        #expect(analyzer.repCount == 3)
        #expect(reps.count == 3)
        #expect(reps.allSatisfy { $0.isClean })
        #expect(issues(events).isEmpty)
        #expect(reps.allSatisfy { abs($0.summary.minMetric - 80) < 0.5 })
    }

    @Test func shallowSquatsAreFlagged() {
        var analyzer = SquatAnalyzer()
        let events = run(&analyzer, SyntheticPose.squatFrames(reps: 3, bottom: 120))
        let reps = completedReps(events)
        #expect(reps.count == 3)
        #expect(reps.allSatisfy { $0.issues == [.insufficientDepth] })
        #expect(issues(events) == [.insufficientDepth, .insufficientDepth, .insufficientDepth])
    }

    @Test func issueIsEmittedBeforeRepCompleted() {
        var analyzer = SquatAnalyzer()
        let events = run(&analyzer, SyntheticPose.squatFrames(reps: 1, bottom: 120))
        let issueIndex = events.firstIndex(of: .issue(.insufficientDepth))
        let completedIndex = events.firstIndex { event in
            if case .repCompleted = event { return true }
            return false
        }
        #expect(issueIndex != nil && completedIndex != nil)
        if let issueIndex, let completedIndex {
            #expect(issueIndex < completedIndex)
        }
    }

    @Test func tooShallowMovementIsNotARep() {
        var analyzer = SquatAnalyzer()
        let events = run(&analyzer, SyntheticPose.squatFrames(reps: 3, bottom: 145))
        #expect(analyzer.repCount == 0)
        #expect(completedReps(events).isEmpty)
    }

    @Test func excessiveTorsoLeanIsFlagged() {
        var analyzer = SquatAnalyzer()
        let events = run(&analyzer, SyntheticPose.squatFrames(reps: 2, bottom: 80, torsoLean: 60))
        let reps = completedReps(events)
        #expect(reps.count == 2)
        #expect(reps.allSatisfy { $0.issues == [.torsoTooFarForward] })
    }

    @Test func kneesCavingInFromFrontAreFlaggedOnce() {
        var analyzer = SquatAnalyzer()
        let frames = (0..<30).map { SyntheticPose.frontLegs(kneeSpread: 0.06, timestamp: Double($0) / 30) }
        let events = run(&analyzer, frames)
        #expect(issues(events) == [.kneesCaveIn])
    }

    @Test func kneesOverAnklesFromFrontAreFine() {
        var analyzer = SquatAnalyzer()
        let frames = (0..<30).map { SyntheticPose.frontLegs(kneeSpread: 0.24, timestamp: Double($0) / 30) }
        #expect(issues(run(&analyzer, frames)).isEmpty)
    }

    @Test func caveInIsNotCheckedFromTheSide() {
        let analyzer = SquatAnalyzer()
        let frame = SyntheticPose.sideSquat(kneeAngle: 90, timestamp: 0)
        #expect(analyzer.kneeToAnkleRatio(in: frame) == nil)
    }

    @Test func bodyNotVisibleAfterDelayOncePerGap() {
        var analyzer = SquatAnalyzer()
        var frames = (0..<30).map { PoseFrame(timestamp: Double($0) / 30, joints: [:]) }
        frames.append(SyntheticPose.sideSquat(kneeAngle: 175, timestamp: 1.0))
        frames += (31..<61).map { PoseFrame(timestamp: Double($0) / 30, joints: [:]) }
        let events = run(&analyzer, frames)
        #expect(issues(events) == [.bodyNotVisible, .bodyNotVisible])
        #expect(analyzer.currentMetric == nil)
    }

    @Test func lowConfidenceJointsCountAsMissing() {
        var analyzer = SquatAnalyzer()
        let frames = (0..<30).map { SyntheticPose.sideSquat(kneeAngle: 170, timestamp: Double($0) / 30, confidence: 0.1) }
        #expect(issues(run(&analyzer, frames)) == [.bodyNotVisible])
    }

    @Test func currentMetricTracksKneeAngle() throws {
        var analyzer = SquatAnalyzer()
        _ = analyzer.process(SyntheticPose.sideSquat(kneeAngle: 123, timestamp: 0))
        let metric = try #require(analyzer.currentMetric)
        #expect(abs(metric - 123) < 1e-6)
    }

    @Test func resetStartsNewSet() {
        var analyzer = SquatAnalyzer()
        _ = run(&analyzer, SyntheticPose.squatFrames(reps: 2, bottom: 80))
        #expect(analyzer.repCount == 2)
        analyzer.reset()
        #expect(analyzer.repCount == 0)
        #expect(analyzer.phase == .idle)
    }

    @Test func customThresholdsAreRespected() {
        var thresholds = Thresholds()
        thresholds.squatDepthKneeAngle = 125
        var analyzer = SquatAnalyzer(thresholds: thresholds)
        let events = run(&analyzer, SyntheticPose.squatFrames(reps: 1, bottom: 120))
        #expect(completedReps(events).first?.isClean == true)
    }
}

@Suite struct PushUpAnalyzerTests {
    private func frames(bottom: Double, hipOffset: Double = 0, reps: Int = 3) -> [PoseFrame] {
        SyntheticPose.repSeries(reps: reps, top: 170, bottom: bottom).map {
            SyntheticPose.pushUp(elbowAngle: $0.value, hipOffset: hipOffset, timestamp: $0.time)
        }
    }

    @Test func goodPushUpsAreClean() {
        var analyzer = PushUpAnalyzer()
        let reps = completedReps(run(&analyzer, frames(bottom: 80)))
        #expect(reps.count == 3)
        #expect(reps.allSatisfy { $0.isClean })
    }

    @Test func shallowPushUpsAreFlagged() {
        var analyzer = PushUpAnalyzer()
        let reps = completedReps(run(&analyzer, frames(bottom: 108)))
        #expect(reps.count == 3)
        #expect(reps.allSatisfy { $0.issues == [.insufficientDepth] })
    }

    @Test func saggingHipsAreFlagged() {
        var analyzer = PushUpAnalyzer()
        let reps = completedReps(run(&analyzer, frames(bottom: 80, hipOffset: 0.08)))
        #expect(reps.count == 3)
        #expect(reps.allSatisfy { $0.issues == [.hipsSagging] })
    }

    @Test func pikedHipsAreFlagged() {
        var analyzer = PushUpAnalyzer()
        let reps = completedReps(run(&analyzer, frames(bottom: 80, hipOffset: -0.08)))
        #expect(reps.count == 3)
        #expect(reps.allSatisfy { $0.issues == [.hipsTooHigh] })
    }

    @Test func syntheticElbowAngleIsExact() throws {
        var analyzer = PushUpAnalyzer()
        _ = analyzer.process(SyntheticPose.pushUp(elbowAngle: 97, timestamp: 0))
        let metric = try #require(analyzer.currentMetric)
        #expect(abs(metric - 97) < 1e-6)
    }
}

@Suite struct LungeAnalyzerTests {
    @Test func deepLungesAreClean() {
        var analyzer = LungeAnalyzer()
        let reps = completedReps(run(&analyzer, SyntheticPose.squatFrames(reps: 3, bottom: 90, torsoLean: 10)))
        #expect(reps.count == 3)
        #expect(reps.allSatisfy { $0.isClean })
    }

    @Test func shallowLungesAreFlagged() {
        var analyzer = LungeAnalyzer()
        let reps = completedReps(run(&analyzer, SyntheticPose.squatFrames(reps: 2, bottom: 115, torsoLean: 10)))
        #expect(reps.count == 2)
        #expect(reps.allSatisfy { $0.issues == [.insufficientDepth] })
    }

    @Test func leaningLungesAreFlagged() {
        var analyzer = LungeAnalyzer()
        let reps = completedReps(run(&analyzer, SyntheticPose.squatFrames(reps: 2, bottom: 90, torsoLean: 40)))
        #expect(reps.count == 2)
        #expect(reps.allSatisfy { $0.issues == [.torsoTooFarForward] })
    }

    @Test func usesTheMoreBentKnee() throws {
        let front = SyntheticPose.sideLeg(kneeAngle: 95, torsoLean: 10)
        let back = SyntheticPose.sideLeg(kneeAngle: 130, torsoLean: 10)
        let frame = PoseFrame(timestamp: 0, joints: [
            .leftHip: JointPoint(location: front.hip, confidence: 0.9),
            .leftKnee: JointPoint(location: front.knee, confidence: 0.9),
            .leftAnkle: JointPoint(location: front.ankle, confidence: 0.9),
            .rightHip: JointPoint(location: back.hip, confidence: 0.9),
            .rightKnee: JointPoint(location: back.knee, confidence: 0.9),
            .rightAnkle: JointPoint(location: back.ankle, confidence: 0.9),
        ])
        var analyzer = LungeAnalyzer()
        _ = analyzer.process(frame)
        let metric = try #require(analyzer.currentMetric)
        #expect(abs(metric - 95) < 1e-6)
    }
}

@Suite struct FormRulesTests {
    @Test func factoryBuildsMatchingAnalyzers() {
        for exercise in Exercise.allCases {
            let analyzer = exercise.makeAnalyzer()
            #expect(analyzer.exercise == exercise)
            #expect(analyzer.repCount == 0)
            #expect(analyzer.phase == .idle)
        }
    }

    @Test func factoryPassesConfiguration() {
        var thresholds = Thresholds()
        thresholds.squatMaxTorsoLean = 42
        let analyzer = Exercise.squat.makeAnalyzer(thresholds: thresholds, aspectRatio: 0.5625)
        #expect(analyzer.thresholds.squatMaxTorsoLean == 42)
        #expect(analyzer.aspectRatio == 0.5625)
    }

    @Test func existentialAnalyzerCountsReps() {
        var analyzer = Exercise.squat.makeAnalyzer()
        var count = 0
        for frame in SyntheticPose.squatFrames(reps: 2, bottom: 80) {
            count += completedReps(analyzer.process(frame)).count
        }
        #expect(count == 2)
        #expect(analyzer.repCount == 2)
    }

    @Test func cuesAreRussianAndNonEmpty() {
        for issue in FormIssue.allCases {
            #expect(!issue.cue.isEmpty)
        }
        #expect(FormIssue.kneesCaveIn.cue == "Колени наружу")
    }

    @Test func severityOrdering() {
        #expect(FormSeverity.info < FormSeverity.warning)
        #expect(FormSeverity.warning < FormSeverity.critical)
        #expect(FormIssue.kneesCaveIn.severity == .critical)
        #expect(FormIssue.bodyNotVisible.severity == .info)
    }

    @Test func defaultThresholdsAreConsistent() {
        let t = Thresholds.default
        #expect(t.squatTopKneeAngle - t.hysteresis > t.squatBottomKneeAngle + t.hysteresis)
        #expect(t.squatDepthKneeAngle < t.squatBottomKneeAngle)
        #expect(t.pushUpDepthElbowAngle < t.pushUpBottomElbowAngle)
        #expect(t.lungeDepthKneeAngle < t.lungeBottomKneeAngle)
    }
}
