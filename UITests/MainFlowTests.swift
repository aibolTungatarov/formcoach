import XCTest

/// Walks through the app in both languages. The simulator has no camera, so the demo does the set.
@MainActor
final class MainFlowTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testRussian() throws {
        try walkThrough(Texts(
            language: "ru", workout: "Тренировка", squats: "Приседания", counted: "повторени", finish: "Завершить",
            report: "Итоги подхода", review: "Разбор подхода", nextSet: "Начать подход", progress: "Прогресс",
            settings: "Настройки", done: "Готово", coach: "Тренер", plan: "План на неделю"
        ))
    }

    func testEnglish() throws {
        try walkThrough(Texts(
            language: "en", workout: "Workout", squats: "Squats", counted: "rep", finish: "Finish",
            report: "Set Summary", review: "Set Review", nextSet: "Start Set", progress: "Progress",
            settings: "Settings", done: "Done", coach: "Coach", plan: "Weekly Plan"
        ))
    }

    /// The demo athlete moves, the model recognizes the exercise, and its workout opens by itself.
    func testRecognizesTheExercise() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-hasCompletedOnboarding", "YES", "-voiceCues", "NO"]
        app.launch()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Detect Exercise'")).firstMatch.tap()
        XCTAssert(app.buttons["Not that, look again"].waitForExistence(timeout: 60))
        capture(app, "en-7-recognized")
        XCTAssert(app.navigationBars["Squats"].waitForExistence(timeout: 20))
    }

    private struct Texts {
        var language, workout, squats, counted, finish, report, review, nextSet, progress, settings, done, coach, plan: String
    }

    private func walkThrough(_ texts: Texts) throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(texts.language))", "-hasCompletedOnboarding", "YES", "-voiceCues", "NO",
        ]
        app.launch()

        XCTAssert(app.navigationBars[texts.workout].waitForExistence(timeout: 30))
        try audit(app)
        capture(app, "\(texts.language)-1-workout")

        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", texts.squats)).firstMatch.tap()
        // At least three reps: the demo does a shallow one second, so there is something to review.
        let counter = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[3-9],? .*\(texts.counted).*"))
        XCTAssert(counter.firstMatch.waitForExistence(timeout: 60))
        capture(app, "\(texts.language)-2-set")

        app.buttons[texts.finish].tap()
        XCTAssert(app.navigationBars[texts.report].waitForExistence(timeout: 10))
        XCTAssert(app.staticTexts[texts.review].waitForExistence(timeout: 10))
        XCTAssert(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", texts.nextSet)).firstMatch.exists)
        capture(app, "\(texts.language)-3-report")
        try audit(app)

        app.terminate()
        app.launch()
        app.tabBars.buttons[texts.progress].tap()
        XCTAssert(app.navigationBars[texts.progress].waitForExistence(timeout: 10))
        // The set that was just finished is in the history.
        XCTAssert(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", texts.squats)).firstMatch.waitForExistence(timeout: 10))
        capture(app, "\(texts.language)-4-progress")
        try audit(app)
        app.buttons[texts.settings].tap()
        XCTAssert(app.navigationBars[texts.settings].waitForExistence(timeout: 10))
        capture(app, "\(texts.language)-5-settings")

        app.buttons[texts.done].tap()
        app.tabBars.buttons[texts.coach].tap()
        XCTAssert(app.navigationBars[texts.coach].waitForExistence(timeout: 10))
        XCTAssert(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", texts.plan)).firstMatch.exists)
        capture(app, "\(texts.language)-6-coach")
        try audit(app)
    }

    /// Controls without a label for VoiceOver fail the test.
    private func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
