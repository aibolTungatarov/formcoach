import Foundation
import Testing
import FormEngine
@testable import CoachAI

/// The built-in coach in English. Any Cyrillic letter left in an answer is a missed translation.
@Suite struct EnglishCoachTests {
    private static func inEnglish<T>(_ body: () async throws -> T) async rethrows -> T {
        try await AppLanguage.$override.withValue(.english, operation: body)
    }

    private static func entry(_ exercise: Exercise, reps: Int, issue: FormIssue) -> WorkoutHistoryEntry {
        WorkoutHistoryEntry(
            id: UUID(), date: .now, exercise: exercise, reps: reps, score: 60, issues: [issue.title], duration: 30
        )
    }

    private static func squats(_ count: Int) -> [WorkoutHistoryEntry] {
        (0..<count).map { _ in entry(.squat, reps: 8, issue: .kneesCaveIn) }
    }

    private static func hasCyrillic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    @Test(arguments: [0, 55, 75, 95], Exercise.allCases)
    func review(score: Int, exercise: Exercise) async {
        await Self.inEnglish {
            let issues = FormIssue.allCases.filter(\.isTechniqueError).map(\.title)
            let review = TemplateCoachService(maxTips: 10).makeReview(
                SetSummaryInput(exercise: exercise, reps: score == 0 ? 0 : 8, issues: issues + issues, score: score)
            )
            let text = ([review.summary, review.encouragement] + review.tips).joined(separator: "\n")
            #expect(!Self.hasCyrillic(text), "\(text)")
        }
    }

    /// Titles are matched by word stems, so each one must lead to advice of its own and not to the generic one.
    @Test(arguments: FormIssue.allCases.filter(\.isTechniqueError), AppLanguage.allCases)
    func everyIssueHasSpecificAdvice(issue: FormIssue, language: AppLanguage) {
        AppLanguage.$override.withValue(language) {
            #expect(TechniqueAdvice.tip(for: issue.title, exercise: .squat) != TechniqueAdvice.tip(for: "?", exercise: .squat))
        }
    }

    @Test func hipsTooHighAndHipsSaggingGetOppositeAdvice() {
        AppLanguage.$override.withValue(.english) {
            #expect(TechniqueAdvice.tip(for: FormIssue.hipsTooHigh.title, exercise: .pushUp).contains("Lower your hips"))
            #expect(TechniqueAdvice.tip(for: FormIssue.hipsSagging.title, exercise: .pushUp).contains("Brace"))
        }
    }

    @Test func plan() async {
        await Self.inEnglish {
            for goal in CoachProfile.Goal.allCases {
                let history = Self.squats(3)
                let plan = TemplatePlanGenerator().makePlan(for: CoachProfile(goal: goal, level: .advanced), history: history)
                let text = (plan.days.map(\.focus) + [plan.note]).joined(separator: "\n")
                #expect(!Self.hasCyrillic(text), "\(text)")
            }
        }
    }

    @Test(arguments: [
        ("My knee hurts when I squat", CoachTopic.pain),
        ("I have chest pain", .pain),
        ("Why do my knees cave in?", .knees),
        ("How do I squat deeper?", .depth),
        ("How do I keep my body straight in push-ups?", .pushUps),
        ("How many sets should I do?", .volume),
        ("How often should I train?", .volume),
        ("How is my progress?", .progress(nil)),
        ("How did my last squat session go?", .progress(.squat)),
        ("Make me a plan for the week", .plan),
        ("How long can I hold a plank?", .unknown),
        ("How do I lose weight?", .unknown),
        ("Should I round my back?", .back),
        ("How do I do lunges?", .lunges),
        ("Where do I put my phone?", .camera),
        ("Hi!", .greeting),
        ("Thanks", .thanks),
        ("What is the capital of France?", .unknown),
    ])
    func topic(question: String, expected: CoachTopic) {
        #expect(CoachTopic(question: question) == expected)
    }

    @Test(arguments: [
        "My knee hurts", "Why do my knees cave in?", "How deep should I squat?", "Is my back straight?", "How to squat?",
        "How to do push-ups?", "How to do lunges?", "Where do I put the camera?", "Hello", "Thank you", "Weather?",
        "How many sets?", "Make a plan", "How is my progress?",
    ])
    func answersAreInEnglish(question: String) async throws {
        try await Self.inEnglish {
            for history in [[], Self.squats(5)] {
                let answer = try await TemplateChatResponder().answer(
                    to: question, profile: CoachProfile(), history: FakeHistory(history)
                )
                let text = ([answer.text] + answer.suggestions).joined(separator: "\n")
                #expect(!Self.hasCyrillic(text), "\(text)")
            }
        }
    }

    @Test func factsForTheModelAreInEnglish() async throws {
        try await Self.inEnglish {
            let entry = Self.entry(.lunge, reps: 1, issue: .insufficientDepth)
            let text = try await WorkoutHistoryReport.chatContext(from: FakeHistory([entry]))
            #expect(text.contains("Latest set, "))
            #expect(text.contains("1 rep,"))
            #expect(!Self.hasCyrillic(text), "\(text)")
            #expect(CoachModelError.allCases.allSatisfy { !Self.hasCyrillic($0.message) })
        }
    }
}
