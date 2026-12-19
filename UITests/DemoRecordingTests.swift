import XCTest

/// Presents the app slowly, one scene per test, while `scripts/record-demo.sh` records the screen.
///
/// The script and a scene meet through files in `DEMO_DIR`: the scene prepares its first screen and
/// creates `ready`, the script starts recording and creates `go`, the scene plays and creates `done`.
/// Without `DEMO_DIR` the scenes are skipped, so the normal test run stays fast.
@MainActor
final class DemoRecordingTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var directory: URL!
    private var scene = ""

    override func setUp() async throws {
        continueAfterFailure = false
        guard let path = ProcessInfo.processInfo.environment["DEMO_DIR"] else {
            throw XCTSkip("Run through scripts/record-demo.sh")
        }
        directory = URL(filePath: path)
    }

    // MARK: - Scenes

    func test01Onboarding() throws {
        let app = makeApp(onboarded: false)
        app.launch()
        reopenFromHomeScreen(app)
        let next = app.buttons["Далее"]
        XCTAssert(next.waitForExistence(timeout: 30))
        try roll("01_onboarding")
        pause(3)
        still("a")
        next.tap()
        pause(3)
        next.tap()
        pause(4)
        next.tap()
        XCTAssert(app.buttons["Начать"].waitForExistence(timeout: 5))
        pause(2)
        let segments = app.segmentedControls
        segments.element(boundBy: 0).buttons.element(boundBy: 1).tap()
        pause(1.2)
        segments.element(boundBy: 1).buttons.element(boundBy: 1).tap()
        pause(1.8)
        still("b")
        app.buttons["Начать"].tap()
        XCTAssert(app.navigationBars["Тренировка"].waitForExistence(timeout: 10))
        pause(2.5)
        cut()
    }

    func test02WorkoutPicker() throws {
        let app = launch()
        try roll("02_workout_picker")
        pause(3)
        still("a")
        drag(app, by: -0.25)
        pause(2)
        drag(app, by: 0.25)
        pause(1)
        exercise(app, "Отжимания").tap()
        pause(2.5)
        still("b")
        pause(2.5)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        pause(2)
        cut()
    }

    func test03LiveSet() throws {
        let app = launch()
        try roll("03_live_set")
        pause(1.5)
        exercise(app, "Приседания").tap()
        waitForReps(app, atLeast: 2, noun: "повторени")
        still("a")
        waitForReps(app, atLeast: 5, noun: "повторени")
        // The fifth rep is one of the bad ones: its cue is on the screen now.
        pause(0.4)
        still("b")
        waitForReps(app, atLeast: 8, noun: "повторени")
        pause(1)
        app.buttons["Завершить"].tap()
        XCTAssert(app.navigationBars["Итоги подхода"].waitForExistence(timeout: 10))
        pause(2)
        cut()
    }

    func test04SetReport() throws {
        let app = launch()
        exercise(app, "Приседания").tap()
        waitForReps(app, atLeast: 7, noun: "повторени")
        try roll("04_set_report")
        pause(1)
        app.buttons["Завершить"].tap()
        XCTAssert(app.navigationBars["Итоги подхода"].waitForExistence(timeout: 10))
        waitForReview(app)
        pause(2)
        still("a")
        pause(3)
        drag(app, by: -0.3)
        pause(4)
        drag(app, by: -0.3)
        pause(2.5)
        still("b")
        drag(app, by: -0.3)
        pause(2)
        app.buttons["Добавить 30 секунд отдыха"].tap()
        pause(2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Начать подход'")).firstMatch.tap()
        pause(3)
        cut()
    }

    func test05Recognition() throws {
        let app = launch()
        try roll("05_recognition")
        pause(1.5)
        exercise(app, "Определить упражнение").tap()
        XCTAssert(app.buttons["Не то, смотри ещё"].waitForExistence(timeout: 60))
        still("a")
        XCTAssert(app.navigationBars["Приседания"].waitForExistence(timeout: 20))
        pause(4)
        still("b")
        pause(3)
        cut()
    }

    func test06Progress() throws {
        let app = launch()
        try roll("06_progress")
        pause(1)
        app.tabBars.buttons["Прогресс"].tap()
        pause(3)
        still("a")
        drag(app, by: -0.35)
        pause(3)
        drag(app, by: -0.35)
        pause(3)
        still("b")
        drag(app, by: -0.35)
        pause(2)
        let past = app.buttons.matching(NSPredicate(format: "label CONTAINS 'повторени' AND label CONTAINS ' · '"))
        let visible = try XCTUnwrap(past.allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY > app.frame.height * 0.3 })
        visible.tap()
        XCTAssert(app.navigationBars["Итоги подхода"].waitForExistence(timeout: 10))
        waitForReview(app)
        pause(3)
        drag(app, by: -0.35)
        pause(2.5)
        cut()
    }

    func test07CoachChat() throws {
        let app = launch()
        app.tabBars.buttons["Тренер"].tap()
        XCTAssert(app.navigationBars["Тренер"].waitForExistence(timeout: 10))
        try roll("07_coach_chat")
        pause(3)
        let field = app.descendants(matching: .any).matching(
            NSPredicate(format: "placeholderValue == 'Спроси тренера'")
        ).firstMatch
        field.tap()
        pause(0.8)
        // Through the app: the field loses its placeholder, by which it was found, at the first letter.
        for letter in "Почему у меня колени заваливаются внутрь?" { app.typeText(String(letter)) }
        pause(1)
        app.buttons["Отправить"].tap()
        pause(3)
        still("a")
        XCTAssert(app.buttons["Отправить"].waitForExistence(timeout: 60))
        pause(2)
        // Pulling the answer down hides the keyboard and shows the answer from its beginning.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(
            forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)),
            withVelocity: 700, thenHoldForDuration: 0.1
        )
        pause(5)
        still("b")
        pause(1)
        cut()
    }

    func test08WeeklyPlan() throws {
        let app = launch()
        app.tabBars.buttons["Тренер"].tap()
        XCTAssert(app.navigationBars["Тренер"].waitForExistence(timeout: 10))
        try roll("08_weekly_plan")
        pause(1.5)
        exercise(app, "Под твою цель").tap()
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Цель: '")).firstMatch
            .waitForExistence(timeout: 90))
        pause(3)
        still("a")
        for _ in 0..<3 {
            drag(app, by: -0.35)
            pause(2.2)
        }
        still("b")
        pause(1)
        cut()
    }

    func test09Settings() throws {
        // Nothing speaks on this screen, so the voice switch may show its real default.
        let app = launch(mutesVoice: false)
        app.tabBars.buttons["Прогресс"].tap()
        XCTAssert(app.navigationBars["Прогресс"].waitForExistence(timeout: 10))
        try roll("09_settings")
        pause(1)
        app.buttons["Настройки"].tap()
        pause(2)
        app.navigationBars["Настройки"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)))
        pause(2.5)
        still("a")
        let haptics = app.switches["Вибрация"]
        haptics.switches.firstMatch.tap()
        pause(1.2)
        haptics.switches.firstMatch.tap()
        pause(1.2)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Отдых'")).firstMatch.tap()
        pause(2)
        still("b")
        app.buttons["1:30"].tap()
        pause(1.5)
        drag(app, by: -0.3)
        pause(2)
        app.buttons["Готово"].tap()
        pause(1)
        cut()
    }

    func test10LiveActivity() throws {
        // iOS asks twice: whether to allow them and, with a later one, whether to go on.
        allowLiveActivities()
        allowLiveActivities()
        let app = launch()
        exercise(app, "Приседания").tap()
        waitForReps(app, atLeast: 2, noun: "повторени")
        try roll("10_live_activity")
        waitForReps(app, atLeast: 4, noun: "повторени")
        showFirstHomePage()
        pause(2)
        still("a")
        // Holding the Dynamic Island expands it.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.2)
        pause(3)
        still("b")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        pause(1.5)
        openNotificationCenter()
        pause(4)
        still("c")
        cut()
    }

    func test11Widgets() throws {
        showFirstHomePage()
        let widgets = springboard.icons.matching(NSPredicate(format: "label == 'FormCoach'"))
        // They stay after the first recording.
        if widgets.count < 3 { try addWidgets() }
        let app = launch()
        app.tabBars.buttons["Прогресс"].tap()
        pause(1)
        try roll("11_widgets")
        pause(1.5)
        showFirstHomePage()
        pause(4)
        still("a")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
        XCTAssert(app.wait(for: .runningForeground, timeout: 10))
        pause(2)
        cut()
    }

    func test12English() throws {
        let app = launch(language: "en", title: "Workout")
        try roll("12_english")
        pause(2)
        exercise(app, "Squats").tap()
        waitForReps(app, atLeast: 5, noun: "rep")
        pause(0.4)
        still("a")
        waitForReps(app, atLeast: 6, noun: "rep")
        app.buttons["Finish"].tap()
        XCTAssert(app.navigationBars["Set Summary"].waitForExistence(timeout: 10))
        waitForReview(app, loading: "Reviewing")
        pause(3)
        still("b")
        drag(app, by: -0.3)
        pause(3)
        cut()
    }

    // MARK: - Recording

    /// Waits until the script records the screen.
    private func roll(_ name: String) throws {
        scene = name
        try Data(name.utf8).write(to: directory.appending(path: "ready"))
        let go = directory.appending(path: "go")
        let deadline = Date.now + 60
        while !FileManager.default.fileExists(atPath: go.path) {
            guard Date.now < deadline else { return XCTFail("The recording did not start") }
            pause(0.1)
        }
    }

    private func cut() {
        FileManager.default.createFile(atPath: directory.appending(path: "done").path, contents: nil)
        // Leaves the last screen in place until the recording has ended.
        pause(2)
    }

    private func still(_ suffix: String) {
        let image = XCUIScreen.main.screenshot().pngRepresentation
        try? image.write(to: directory.appending(path: "\(scene)_\(suffix).png"))
    }

    // MARK: - Steps

    private func makeApp(language: String = "ru", onboarded: Bool = true, mutesVoice: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ru" ? "ru_RU" : "en_US",
        ]
        if mutesVoice { app.launchArguments += ["-voiceCues", "NO"] }
        if onboarded { app.launchArguments += ["-hasCompletedOnboarding", "YES"] }
        return app
    }

    private func launch(
        language: String = "ru", title: String = "Тренировка", mutesVoice: Bool = true
    ) -> XCUIApplication {
        let app = makeApp(language: language, mutesVoice: mutesVoice)
        app.launch()
        XCTAssert(app.navigationBars[title].waitForExistence(timeout: 30))
        reopenFromHomeScreen(app)
        return app
    }

    /// An app launched by a test has a "back to ..." label in the status bar; one opened by its icon doesn't.
    private func reopenFromHomeScreen(_ app: XCUIApplication) {
        showFirstHomePage()
        // The app's widgets have the same label and open it too.
        let icons = springboard.icons.matching(NSPredicate(format: "label == 'FormCoach'"))
        for _ in 0..<4 {
            if let icon = icons.allElementsBoundByIndex.first(where: \.isHittable) {
                icon.tap()
                break
            }
            springboard.swipeLeft()
            pause(1)
        }
        XCTAssert(app.wait(for: .runningForeground, timeout: 10))
        pause(1.5)
    }

    private func exercise(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func waitForReps(_ app: XCUIApplication, atLeast count: Int, noun: String) {
        let counter = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "([\(count)-9]|1[0-9]),? .*\(noun).*")
        )
        XCTAssert(counter.firstMatch.waitForExistence(timeout: 60))
    }

    private func waitForReview(_ app: XCUIApplication, loading: String = "Разбираю") {
        let progress = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", loading)).firstMatch
        _ = progress.waitForExistence(timeout: 2)
        XCTAssert(progress.waitForNonExistence(timeout: 60))
    }

    /// Scrolls like a calm finger; negative values move the content up.
    private func drag(_ app: XCUIApplication, by distance: CGFloat) {
        let from: CGFloat = distance < 0 ? 0.68 : 0.35
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from)).press(
            forDuration: 0.05,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from + distance)),
            withVelocity: 350, thenHoldForDuration: 0.1
        )
    }

    /// The test runner's icon is on the second page.
    private func showFirstHomePage() {
        XCUIDevice.shared.press(.home)
        pause(1)
        XCUIDevice.shared.press(.home)
        pause(1)
    }

    /// It is the Lock Screen's twin and shows the same Live Activity.
    private func openNotificationCenter() {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.003))
            .press(forDuration: 0.05, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.8)))
    }

    /// iOS asks under the first activities on the Lock Screen; the clip shouldn't show that.
    private func allowLiveActivities() {
        let app = launch()
        exercise(app, "Приседания").tap()
        waitForReps(app, atLeast: 1, noun: "повторени")
        XCUIDevice.shared.press(.home)
        pause(1)
        openNotificationCenter()
        for title in ["Разрешить", "Разрешать всегда"] {
            let allow = springboard.buttons[title].firstMatch
            if allow.waitForExistence(timeout: 2) { allow.tap() }
        }
        XCUIDevice.shared.press(.home)
        app.terminate()
    }

    private func addWidgets() throws {
        for size in [1, 0] {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
            springboard.buttons["Изменить"].firstMatch.tap()
            springboard.buttons["Добавить виджет"].firstMatch.tap()
            let search = springboard.searchFields.firstMatch
            XCTAssert(search.waitForExistence(timeout: 10))
            search.tap()
            search.typeText("FormCoach")
            let found = springboard.collectionViews.cells.matching(
                NSPredicate(format: "label CONTAINS 'FormCoach'")
            ).firstMatch
            XCTAssert(found.waitForExistence(timeout: 10))
            found.tap()
            pause(1.5)
            for _ in 0..<size { springboard.swipeLeft() }
            pause(1)
            springboard.buttons.matching(NSPredicate(format: "label CONTAINS 'Добавить виджет'")).firstMatch.tap()
            pause(1.5)
            springboard.buttons["Готово"].firstMatch.tap()
            pause(1)
        }
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: .now + seconds)
    }
}
