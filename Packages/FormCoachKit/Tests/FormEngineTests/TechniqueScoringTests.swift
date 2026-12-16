import Foundation
import Testing
import FormEngine

@Suite struct TechniqueScoringTests {
    private func rep(_ issues: [FormIssue], index: Int = 1) -> RepResult {
        RepResult(
            summary: RepSummary(index: index, startTime: 0, endTime: 2, minMetric: 80),
            issues: issues
        )
    }

    @Test(arguments: [
        ([], 100),
        ([.bodyNotVisible], 100),
        ([.insufficientDepth], 80),
        ([.torsoTooFarForward], 80),
        ([.hipsTooHigh], 80),
        ([.kneesCaveIn], 65),
        ([.hipsSagging], 65),
        ([.hipsSagging, .bodyNotVisible], 65),
        ([.insufficientDepth, .torsoTooFarForward], 60),
        ([.kneesCaveIn, .insufficientDepth], 45),
        ([.kneesCaveIn, .insufficientDepth, .torsoTooFarForward], 25),
        (FormIssue.allCases, 0),
    ] as [([FormIssue], Int)])
    func repScoreTable(issues: [FormIssue], expected: Int) {
        #expect(TechniqueScoring.score(rep: rep(issues)) == expected)
        #expect(TechniqueScoring.score(rep: rep(issues.reversed())) == expected)
    }

    @Test func duplicateIssuesCountOnce() {
        #expect(TechniqueScoring.score(issues: [.kneesCaveIn, .kneesCaveIn]) == 65)
    }

    @Test(arguments: [
        ([], 0),
        ([100], 100),
        ([100, 65], 83),        // 82.5 rounds up
        ([100, 100, 80], 93),   // 93.33
        ([0, 0, 0], 0),
        ([150, -20], 50),       // inputs are clamped first
    ] as [([Int], Int)])
    func setScoreTable(scores: [Int], expected: Int) {
        #expect(TechniqueScoring.setScore(repScores: scores) == expected)
    }

    @Test func setScoreUsesRepScores() {
        #expect(TechniqueScoring.score(reps: []) == 0)
        #expect(TechniqueScoring.score(reps: [rep([]), rep([.kneesCaveIn], index: 2)]) == 83)
    }

    @Test func higherSeverityCostsMore() {
        let penalties = FormSeverity.allCases.sorted().map(TechniqueScoring.penalty(for:))
        #expect(penalties == [0, 20, 35])
    }

    @Test func titlesAreUniqueAndDifferFromCues() {
        #expect(FormIssue.kneesCaveIn.title == "Колени заваливаются внутрь")
        #expect(Set(FormIssue.allCases.map(\.title)).count == FormIssue.allCases.count)
        #expect(FormIssue.allCases.allSatisfy { !$0.title.isEmpty && $0.title != $0.cue })
    }
}
