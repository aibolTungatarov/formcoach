import Foundation
import Testing
import FormEngine
@testable import FeatureUI

/// Everything that runs on the main actor for each camera frame, apart from drawing.
@Suite struct FrameCostTests {
    @Test(arguments: Exercise.allCases)
    func analysisIsFarFasterThanTheCamera(exercise: Exercise) {
        let frames = (0..<3_000).map { index in
            DemoPoseProvider.frame(for: exercise, at: Double(index) / 30)
        }
        var smoother = PoseSmoother()
        var starter = SetStarter(exercise: exercise)
        var analyzer = exercise.makeAnalyzer(aspectRatio: DemoPoseProvider.aspectRatio)
        var scheduler = CueScheduler()
        let time = ContinuousClock().measure {
            for frame in frames {
                let smooth = smoother.smooth(frame)
                _ = starter.process(smooth, aspectRatio: DemoPoseProvider.aspectRatio)
                _ = scheduler.update(analyzer.process(smooth), at: smooth.timestamp)
            }
        }
        let perFrame = time / frames.count
        print("Frame cost, \(exercise.rawValue): \(perFrame)")
        // A frame lasts 33 ms. This is an unoptimized build on a possibly busy machine, so the limit
        // only catches a change of the order of magnitude.
        #expect(perFrame < .milliseconds(3))
    }
}
