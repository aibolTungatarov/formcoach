import Foundation
import Testing
@testable import FormEngine

@Suite struct OneEuroFilterTests {
    @Test func firstSamplePassesThrough() {
        var filter = OneEuroFilter()
        let first = filter.filter(0.42, timestamp: 0)
        #expect(first == 0.42)
        #expect(filter.lastValue == 0.42)
    }

    @Test func smoothsNoise() {
        var filter = OneEuroFilter(minCutoff: 1.0, beta: 0)
        var inputError = 0.0
        var outputError = 0.0
        for i in 0..<300 {
            let t = Double(i) / 30
            let noise = (i % 2 == 0 ? 0.05 : -0.05) + 0.02 * sin(Double(i) * 2.3)
            let out = filter.filter(0.5 + noise, timestamp: t)
            if i >= 30 {
                inputError += abs(noise)
                outputError += abs(out - 0.5)
            }
        }
        #expect(outputError < inputError * 0.3)
    }

    @Test func convergesAfterStep() {
        var filter = OneEuroFilter()
        _ = filter.filter(0, timestamp: 0)
        var out = 0.0
        for i in 1...60 {
            out = filter.filter(1, timestamp: Double(i) / 30)
        }
        #expect(abs(out - 1) < 0.01)
    }

    @Test func betaReducesLagOnFastMotion() {
        var slow = OneEuroFilter(minCutoff: 1.0, beta: 0)
        var fast = OneEuroFilter(minCutoff: 1.0, beta: 10)
        var slowLag = 0.0
        var fastLag = 0.0
        for i in 0...30 {
            let t = Double(i) / 30
            let value = t  // ramp: 1 unit / second
            slowLag = value - slow.filter(value, timestamp: t)
            fastLag = value - fast.filter(value, timestamp: t)
        }
        #expect(fastLag < slowLag)
        #expect(fastLag >= 0)
    }

    @Test func nonAdvancingTimestampIsIgnored() {
        var filter = OneEuroFilter()
        _ = filter.filter(1, timestamp: 1)
        let same = filter.filter(5, timestamp: 1)
        let earlier = filter.filter(5, timestamp: 0.5)
        #expect(same == 1)
        #expect(earlier == 1)
    }

    @Test func resetForgetsHistory() {
        var filter = OneEuroFilter()
        _ = filter.filter(1, timestamp: 0)
        filter.reset()
        #expect(filter.lastValue == nil)
        let fresh = filter.filter(7, timestamp: 0.1)
        #expect(fresh == 7)
    }

    @Test func poseSmootherSmoothsJointsAndKeepsConfidence() {
        var smoother = PoseSmoother()
        var lastFrame: PoseFrame?
        for i in 0..<90 {
            let jitter = i % 2 == 0 ? 0.01 : -0.01
            let frame = PoseFrame(timestamp: Double(i) / 30, joints: [
                .leftKnee: JointPoint(location: Point2D(x: 0.5 + jitter, y: 0.6 - jitter), confidence: 0.8),
            ])
            lastFrame = smoother.smooth(frame)
        }
        let knee = lastFrame?.joints[.leftKnee]
        #expect(knee?.confidence == 0.8)
        #expect(abs((knee?.location.x ?? 0) - 0.5) < 0.005)
        #expect(abs((knee?.location.y ?? 0) - 0.6) < 0.005)
    }

    @Test func poseSmootherResetsAfterGap() {
        var smoother = PoseSmoother(resetAfterGap: 0.5)
        _ = smoother.smooth(PoseFrame(timestamp: 0, joints: [.nose: JointPoint(location: Point2D(x: 0.1, y: 0.1), confidence: 1)]))
        let later = smoother.smooth(PoseFrame(timestamp: 2, joints: [.nose: JointPoint(location: Point2D(x: 0.9, y: 0.9), confidence: 1)]))
        #expect(later.joints[.nose]?.location == Point2D(x: 0.9, y: 0.9))
    }
}
