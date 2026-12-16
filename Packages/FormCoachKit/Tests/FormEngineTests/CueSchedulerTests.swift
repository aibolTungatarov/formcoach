import Foundation
import Testing
@testable import FormEngine

@Suite("Cue scheduler")
struct CueSchedulerTests {
    private func rep(_ index: Int, _ issues: FormIssue...) -> FormEvent {
        .repCompleted(RepResult(
            summary: RepSummary(index: index, startTime: 0, endTime: 1, minMetric: 90), issues: issues
        ))
    }

    // MARK: - Priority

    @Test func theMostSeriousIssueWins() {
        var scheduler = CueScheduler()
        let cue = scheduler.update([.issue(.insufficientDepth), .issue(.kneesCaveIn), .issue(.torsoTooFarForward)], at: 0)
        #expect(cue == .issue(.kneesCaveIn))
        // The others were outranked, so they are not spoken later either.
        #expect(scheduler.update([], at: 3) == nil)
    }

    @Test func aWaitingCriticalIssueIsNotReplacedByAMinorOne() {
        var scheduler = CueScheduler()
        _ = scheduler.update([.issue(.insufficientDepth)], at: 0)
        _ = scheduler.update([.issue(.kneesCaveIn)], at: 2)
        _ = scheduler.update([.issue(.torsoTooFarForward)], at: 2.5)
        #expect(scheduler.update([], at: 3) == .issue(.kneesCaveIn))
    }

    @Test func anIssueIsMoreImportantThanTheCount() {
        var scheduler = CueScheduler()
        #expect(scheduler.update([.issue(.insufficientDepth), rep(1, .insufficientDepth)], at: 0) == .issue(.insufficientDepth))
    }

    // MARK: - Cooldown

    @Test func anIssueWaitsForTheCooldown() {
        var scheduler = CueScheduler()
        #expect(scheduler.update([.issue(.insufficientDepth)], at: 0) != nil)
        #expect(scheduler.update([.issue(.torsoTooFarForward)], at: 2) == nil)
        #expect(scheduler.update([], at: 2.9) == nil)
        #expect(scheduler.update([], at: 3) == .issue(.torsoTooFarForward))
        #expect(scheduler.update([], at: 3.1) == nil)
    }

    @Test func aStaleIssueIsDropped() {
        var scheduler = CueScheduler()
        _ = scheduler.update([.issue(.insufficientDepth)], at: 0)
        _ = scheduler.update([.issue(.torsoTooFarForward)], at: 1)
        #expect(scheduler.update([], at: 3) == nil)
        // It was never spoken, so its next occurrence counts as the first one.
        #expect(scheduler.update([.issue(.torsoTooFarForward)], at: 4) == .issue(.torsoTooFarForward))
    }

    @Test func pausingDropsTheWaitingIssue() {
        var scheduler = CueScheduler()
        _ = scheduler.update([.issue(.insufficientDepth)], at: 0)
        _ = scheduler.update([.issue(.torsoTooFarForward)], at: 2)
        scheduler.dropWaiting()
        #expect(scheduler.update([], at: 3) == nil)
    }

    // MARK: - Repetition

    @Test func anIssueIsRepeatedOnlyIfItPersists() {
        var scheduler = CueScheduler()
        let spoken = (1...5).map { index in
            scheduler.update([.issue(.insufficientDepth), rep(index, .insufficientDepth)], at: Double(index) * 5)
        }
        #expect(spoken == [.issue(.insufficientDepth), .repCount(2), .issue(.insufficientDepth), .repCount(4), .issue(.insufficientDepth)])
    }

    @Test func aCleanRepBreaksThePersistence() {
        var scheduler = CueScheduler()
        _ = scheduler.update([.issue(.insufficientDepth), rep(1, .insufficientDepth)], at: 5)
        _ = scheduler.update([.issue(.insufficientDepth), rep(2, .insufficientDepth)], at: 10)
        _ = scheduler.update([rep(3)], at: 15)
        #expect(scheduler.update([.issue(.insufficientDepth), rep(4, .insufficientDepth)], at: 20) == .repCount(4))
    }

    @Test func aNewSetForgetsWhatWasSaid() {
        var scheduler = CueScheduler()
        _ = scheduler.update([.issue(.insufficientDepth)], at: 100)
        scheduler.reset()
        #expect(scheduler.update([.issue(.insufficientDepth)], at: 1) == .issue(.insufficientDepth))
    }

    @Test func invisibilityIsRepeatedByTime() {
        var scheduler = CueScheduler()
        #expect(scheduler.update([.issue(.bodyNotVisible)], at: 0) != nil)
        #expect(scheduler.update([.issue(.bodyNotVisible)], at: 6) == nil)
        #expect(scheduler.update([.issue(.bodyNotVisible)], at: 11) == .issue(.bodyNotVisible))
    }

    // MARK: - Counting

    @Test func countsCleanReps() {
        var scheduler = CueScheduler()
        #expect(scheduler.update([rep(1)], at: 1) == .repCount(1))
        #expect(scheduler.update([rep(2)], at: 2) == .repCount(2))
    }

    @Test func theCountDoesNotCutOffAnIssue() {
        var scheduler = CueScheduler()
        _ = scheduler.update([.issue(.torsoTooFarForward)], at: 1)
        #expect(scheduler.update([rep(1, .torsoTooFarForward)], at: 2) == nil)
        #expect(scheduler.update([rep(2)], at: 4) == .repCount(2))
    }

    @Test func countingCanBeTurnedOff() {
        var scheduler = CueScheduler()
        scheduler.configuration.countsReps = false
        #expect(scheduler.update([rep(1)], at: 1) == nil)
        #expect(scheduler.update([.issue(.insufficientDepth)], at: 2) == .issue(.insufficientDepth))
    }
}
