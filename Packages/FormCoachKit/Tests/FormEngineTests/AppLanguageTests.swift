import Testing
@testable import FormEngine

@Suite struct AppLanguageTests {
    @Test func followsTheLanguageOfTheBundle() {
        #expect(AppLanguage(available: ["ru", "en"], preferred: ["en"]) == .english)
        #expect(AppLanguage(available: ["ru", "en"], preferred: ["en-GB", "ru"]) == .english)
        #expect(AppLanguage(available: ["ru", "en"], preferred: ["ru"]) == .russian)
    }

    /// Unit tests run in such a bundle.
    @Test func usesRussianWhenTheBundleIsNotLocalized() {
        #expect(AppLanguage(available: ["en"], preferred: ["en"]) == .russian)
        #expect(AppLanguage.current == .russian)
    }

    @Test func countsNounsInBothLanguages() {
        #expect([1, 3, 5, 11, 21].map(CountText.reps) == [
            "1 повторение", "3 повторения", "5 повторений", "11 повторений", "21 повторение",
        ])
        AppLanguage.$override.withValue(.english) {
            #expect([0, 1, 5].map(CountText.reps) == ["0 reps", "1 rep", "5 reps"])
            #expect(CountText.weeksInARowNoun(1) == "week in a row")
        }
    }

    @Test(arguments: AppLanguage.allCases)
    func everyIssueAndExerciseHasItsOwnText(language: AppLanguage) {
        AppLanguage.$override.withValue(language) {
            #expect(Set(FormIssue.allCases.map(\.title)).count == FormIssue.allCases.count)
            #expect(Set(FormIssue.allCases.map(\.cue)).count == FormIssue.allCases.count)
            #expect(Set(Exercise.allCases.map(\.displayName)).count == Exercise.allCases.count)
        }
    }
}
