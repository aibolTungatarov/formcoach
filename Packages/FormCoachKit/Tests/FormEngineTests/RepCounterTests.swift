import Foundation
import Testing
@testable import FormEngine

@Suite struct RepCounterTests {
    private func feed(_ counter: inout RepCounter, _ values: [Double], fps: Double = 30, start: TimeInterval = 0) -> [RepEvent] {
        var events: [RepEvent] = []
        for (i, value) in values.enumerated() {
            events += counter.update(metric: value, timestamp: start + Double(i) / fps)
        }
        return events
    }

    private func summaries(_ events: [RepEvent]) -> [RepSummary] {
        var result: [RepSummary] = []
        for event in events {
            if case .repCompleted(let summary) = event { result.append(summary) }
        }
        return result
    }

    /// Counts `.repStarted` (isStart) or `.reachedBottom` events.
    private func count(_ events: [RepEvent], isStart: Bool) -> Int {
        var n = 0
        for event in events {
            switch event {
            case .repStarted: if isStart { n += 1 }
            case .reachedBottom: if !isStart { n += 1 }
            default: break
            }
        }
        return n
    }

    @Test func countsThreeSineReps() {
        var counter = RepCounter(configuration: .init(topThreshold: 160, bottomThreshold: 100))
        var events: [RepEvent] = []
        for sample in SyntheticPose.repSeries(reps: 3, bottom: 80) {
            events += counter.update(metric: sample.value, timestamp: sample.time)
        }
        let reps = summaries(events)
        #expect(counter.repCount == 3)
        #expect(reps.map(\.index) == [1, 2, 3])
        #expect(counter.phase == .top)
        #expect(count(events, isStart: true) == 3)
        #expect(count(events, isStart: false) == 3)
        for rep in reps {
            #expect(abs(rep.minMetric - 80) < 0.5)
            #expect(rep.duration > 1 && rep.duration < 2)
        }
        #expect(events.first == .repStarted(index: 1))
    }

    @Test func eventOrderWithinRep() throws {
        var counter = RepCounter()
        let events = feed(&counter, [170, 150, 120, 95, 90, 95, 120, 150, 165], fps: 4)
        try #require(events.count == 3)
        #expect(events[0] == .repStarted(index: 1))
        #expect(events[1] == .reachedBottom(metric: 95))
        let summary = try #require(summaries(events).first)
        #expect(events[2] == .repCompleted(summary))
        #expect(summary.minMetric == 90)
        #expect(summary.index == 1)
        #expect(abs(summary.duration - 1.75) < 1e-9)
    }

    @Test func ignoresJitterAroundTopThreshold() {
        var counter = RepCounter(configuration: .init(topThreshold: 160, bottomThreshold: 100, hysteresis: 5))
        let values = (0..<120).map { 160 + 3.5 * sin(Double($0) * 1.3) }
        let events = feed(&counter, [170] + values)
        #expect(events.isEmpty)
        #expect(counter.repCount == 0)
        #expect(counter.phase == .top)
    }

    @Test func ignoresJitterAroundBottomThreshold() {
        var counter = RepCounter(configuration: .init(topThreshold: 160, bottomThreshold: 100, hysteresis: 5))
        let down = stride(from: 170.0, through: 102, by: -4).map { $0 }
        let jitter = (0..<30).map { 100 + 3.5 * sin(Double($0) * 1.7) }
        let up = stride(from: 104.0, through: 170, by: 4).map { $0 }
        let events = feed(&counter, down + jitter + up)
        #expect(counter.repCount == 1)
        #expect(count(events, isStart: false) == 1)
        #expect(count(events, isStart: true) == 1)
    }

    @Test func rejectsTooFastRep() {
        var counter = RepCounter(configuration: .init(minRepDuration: 0.5))
        let events = feed(&counter, [170, 90, 90, 170])
        #expect(counter.repCount == 0)
        #expect(events.contains(.repDiscarded(minMetric: 90)))
        #expect(counter.phase == .top)
    }

    @Test func partialRepIsDiscarded() {
        var counter = RepCounter()
        let events = feed(&counter, [170, 150, 130, 120, 130, 150, 170], fps: 2)
        #expect(counter.repCount == 0)
        #expect(events.last == .repDiscarded(minMetric: 120))
    }

    @Test func waitsForTopBeforeCounting() {
        var counter = RepCounter()
        let early = feed(&counter, [120, 90, 120, 150])
        #expect(early.isEmpty)
        #expect(counter.phase == .idle)
        _ = feed(&counter, [170], start: 1)
        #expect(counter.phase == .top)
    }

    @Test func bigJumpProducesStartAndBottomTogether() {
        var counter = RepCounter()
        let events = feed(&counter, [170, 80])
        #expect(events == [.repStarted(index: 1), .reachedBottom(metric: 80)])
        #expect(counter.phase == .bottom)
        #expect(counter.isInRep)
    }

    @Test func ignoresNonFiniteValues() {
        var counter = RepCounter()
        _ = counter.update(metric: 170, timestamp: 0)
        let events = counter.update(metric: .nan, timestamp: 0.1)
        #expect(events.isEmpty)
        #expect(counter.phase == .top)
    }

    @Test func resetClearsState() {
        var counter = RepCounter()
        _ = feed(&counter, [170, 140, 90, 140, 170], fps: 2)
        #expect(counter.repCount == 1)
        counter.reset()
        #expect(counter.repCount == 0)
        #expect(counter.phase == .idle)
        #expect(counter.currentMinMetric == nil)
    }
}
