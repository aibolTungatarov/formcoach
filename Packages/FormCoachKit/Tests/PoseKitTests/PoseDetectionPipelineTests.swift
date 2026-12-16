import FormEngine
import Foundation
import Synchronization
import Testing
@testable import PoseKit

@Suite("Detection gate")
struct DetectionGateTests {
    @Test("Images are dropped while a detection is running")
    func dropsWhileBusy() {
        var gate = DetectionGate()
        // `#expect` cannot call mutating methods directly.
        var admitted = [0, 0.033, 0.066].map { gate.admit(at: $0) }
        gate.finish()
        admitted.append(gate.admit(at: 0.1))
        #expect(admitted == [true, false, false, true])
    }

    @Test("A minimum interval limits the rate even when detection is fast")
    func throttles() {
        var gate = DetectionGate()
        gate.minimumInterval = 1.0 / 15
        var admitted = 0
        for index in 0..<30 {
            // 30 fps with 2 ms of jitter.
            let jitter = index.isMultiple(of: 2) ? 0.001 : -0.001
            if gate.admit(at: Double(index) / 30 + jitter) {
                admitted += 1
                gate.finish()
            }
        }
        #expect(admitted == 15)
    }

    @Test("Time going backwards does not block the gate")
    func backwardsTime() {
        var gate = DetectionGate()
        gate.minimumInterval = 0.1
        let first = gate.admit(at: 100)
        gate.finish()
        let second = gate.admit(at: 0)
        #expect(first && second)
    }

    @Test("Detection slows down only under thermal pressure")
    func thermalPolicy() {
        #expect(DetectionGate.minimumInterval(for: .nominal) == 0)
        #expect(DetectionGate.minimumInterval(for: .fair) == 0)
        #expect(DetectionGate.minimumInterval(for: .serious) > 0)
        #expect(DetectionGate.minimumInterval(for: .critical) > DetectionGate.minimumInterval(for: .serious))
    }
}

@Suite("Detection pipeline", .timeLimit(.minutes(1)))
struct PoseDetectionPipelineTests {
    private struct DetectorError: Error {}

    @Test("At most one detection is in flight; the rest are dropped")
    func dropsWhenBusy() async {
        let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
        let (results, resultsContinuation) = AsyncStream.makeStream(of: Int.self)
        let pipeline = PoseDetectionPipeline<Int>(
            detector: { image in
                // Blocks the first image until the test releases it.
                if image == 1 { for await _ in release { break } }
                return PoseFrame(timestamp: Double(image), joints: [:])
            },
            onResult: { image, _ in resultsContinuation.yield(image) }
        )
        #expect(pipeline.submit(1, timestamp: 1))
        #expect(!pipeline.submit(2, timestamp: 2))
        #expect(!pipeline.submit(3, timestamp: 3))
        releaseContinuation.yield()

        var iterator = results.makeAsyncIterator()
        #expect(await iterator.next() == 1)
        await submitWhenFree(4, to: pipeline)
        #expect(await iterator.next() == 4)
    }

    @Test("A failed detection frees the pipeline and gives no result")
    func recoversFromErrors() async {
        let (results, resultsContinuation) = AsyncStream.makeStream(of: Int.self)
        let pipeline = PoseDetectionPipeline<Int>(
            detector: { image in
                if image == 1 { throw DetectorError() }
                return nil
            },
            onResult: { image, pose in
                #expect(pose == nil)
                resultsContinuation.yield(image)
            }
        )
        #expect(pipeline.submit(1, timestamp: 1))
        await submitWhenFree(2, to: pipeline)
        var iterator = results.makeAsyncIterator()
        #expect(await iterator.next() == 2)
    }

    private func submitWhenFree(_ image: Int, to pipeline: PoseDetectionPipeline<Int>) async {
        while !pipeline.submit(image, timestamp: Double(image)) { await Task.yield() }
    }
}
