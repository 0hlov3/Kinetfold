import XCTest

/// Captures screenshots of the workout, Today, calendar, and plan screens for review. Skipped in normal test runs.
///
/// Run it with environment variables for the test runner (xcodebuild passes variables
/// prefixed with `TEST_RUNNER_` to it):
///
///     TEST_RUNNER_KINETFOLD_SCREENSHOTS=1 \
///     TEST_RUNNER_KINETFOLD_LANGUAGE=de \
///     TEST_RUNNER_KINETFOLD_CONTENT_SIZE=UICTContentSizeCategoryAccessibilityXXXL \
///     xcodebuild test -only-testing:KinetfoldUITests/ScreenshotTests ...
///
/// `TEST_RUNNER_KINETFOLD_APPEARANCE=dark` switches the simulator to dark mode. The
/// screenshots are attachments in the result bundle (`xcresulttool export attachments`).
final class ScreenshotTests: XCTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    override func setUpWithError() throws {
        try XCTSkipUnless(
            environment["KINETFOLD_SCREENSHOTS"] != nil, "Screenshots are taken on request only")
        continueAfterFailure = false
    }

    @MainActor
    func testWorkoutScreens() {
        let language = environment["KINETFOLD_LANGUAGE"] ?? "en"
        let region = language == "de" ? "de_DE" : "en_US"
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", region]
        app.launchArguments += ["-KinetfoldInMemoryStore", "-KinetfoldSampleData"]
        if let size = environment["KINETFOLD_CONTENT_SIZE"] {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        XCUIDevice.shared.appearance =
            environment["KINETFOLD_APPEARANCE"] == "dark" ? .dark : .light
        app.launch()

        app.tabBars.buttons.element(boundBy: 2).tap()
        XCTAssertTrue(app.staticTexts["5 × 1000 m Intervals"].waitForExistence(timeout: 5))
        capture("1-library")

        openEditor(of: "5 × 1000 m Intervals", app: app, detail: "2-detail-intervals")
        capture("3-endurance-editor")
        closeEditor(app)

        openEditor(of: "Full Body", app: app, detail: "4-detail-strength")
        capture("5-strength-editor")
        closeEditor(app)

        openEditor(of: "Thursday BodyPump", app: app, detail: nil)
        capture("6-custom-editor")
        closeEditor(app)
    }

    /// Today on Monday (two workouts, one completed), its detail, the rest day on
    /// Tuesday, and the free day on Wednesday, from the sample schedule.
    @MainActor
    func testTodayScreens() {
        for (index, instant) in [
            "2026-12-21T10:00:00+01:00", "2026-12-22T10:00:00+01:00", "2026-12-23T10:00:00+01:00",
        ].enumerated() {
            let app = launchToday(at: instant)
            if index == 0 {
                let rows = app.buttons.matching(identifier: "today-workout")
                XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
                capture("today-1-workouts")
                rows.element(boundBy: 1).tap()
                XCTAssertTrue(app.navigationBars["Full Body"].waitForExistence(timeout: 5))
                capture("today-2-detail")
            } else {
                XCTAssertTrue(app.buttons["next-workout"].waitForExistence(timeout: 10))
                capture(index == 1 ? "today-3-rest-day" : "today-4-free-day")
            }
            app.terminate()
        }
    }

    /// The calendar on Monday 21 December 2026 with the sample schedule: the week, the
    /// month, and a selected day.
    @MainActor
    func testCalendarScreens() {
        let app = launchToday(at: "2026-12-21T10:00:00+01:00")
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["week-title"].waitForExistence(timeout: 10))
        capture("calendar-1-week")
        app.swipeUp()
        capture("calendar-2-week-scrolled")
        app.swipeDown()
        // At accessibility sizes the Week/Month picker is a menu.
        if app.segmentedControls.firstMatch.exists {
            app.segmentedControls.buttons.element(boundBy: 1).tap()
        } else {
            app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH 'View' OR label BEGINSWITH 'Ansicht'")
            ).firstMatch.tap()
            app.buttons.element(matching: NSPredicate(format: "label IN {'Month', 'Monat'}"))
                .firstMatch.tap()
        }
        XCTAssertTrue(
            app.descendants(matching: .any)["month-calendar"].waitForExistence(timeout: 5))
        capture("calendar-3-month")
        app.swipeUp()
        capture("calendar-4-month-day")
    }

    /// The plan screens and the actions on one day, on Thursday 24 December 2026.
    @MainActor
    func testPlanScreens() {
        let app = launchToday(at: "2026-12-24T10:00:00+01:00")
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["week-title"].waitForExistence(timeout: 10))

        app.buttons["training-plans"].tap()
        XCTAssertTrue(app.buttons["plan-row"].firstMatch.waitForExistence(timeout: 5))
        capture("plan-1-list")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()

        // A workout's actions for this day, then its plan through the link.
        let row = app.buttons.matching(identifier: "calendar-occurrence")
            .matching(NSPredicate(format: "label CONTAINS 'Endurance Ride'")).firstMatch
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["occurrence-actions"].waitForExistence(timeout: 5))
        capture("plan-2-occurrence-detail")
        app.buttons["occurrence-actions"].tap()
        sleep(1)
        capture("plan-3-occurrence-actions")
        // Leave the menu through Reschedule, which is worth a screenshot too.
        app.buttons.matching(NSPredicate(format: "label IN {'Reschedule', 'Verschieben'}"))
            .firstMatch.tap()
        XCTAssertTrue(app.buttons["reschedule-done"].waitForExistence(timeout: 5))
        capture("plan-3b-reschedule")
        app.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Abbrechen'}")).firstMatch
            .tap()
        XCTAssertTrue(app.buttons["occurrence-plan"].waitForExistence(timeout: 5))
        app.buttons["occurrence-plan"].tap()
        XCTAssertTrue(app.buttons["plan-edit"].waitForExistence(timeout: 5))
        capture("plan-4-detail")
        let end = app.buttons["plan-end"]
        for _ in 0..<8 where !end.isHittable { app.swipeUp() }
        capture("plan-5-detail-actions")
        end.tap()
        XCTAssertTrue(app.buttons["plan-change-confirm"].waitForExistence(timeout: 5))
        capture("plan-6-end")
        app.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Abbrechen'}")).firstMatch
            .tap()

        app.buttons["plan-edit"].tap()
        XCTAssertTrue(app.textFields["plan-name"].waitForExistence(timeout: 5))
        capture("plan-7-editor")
        app.swipeUp()
        capture("plan-8-editor-days")
        let preview = app.buttons["plan-preview"]
        for _ in 0..<6 where !preview.isHittable { app.swipeUp() }
        preview.tap()
        sleep(1)
        capture("plan-9-preview")
    }

    @MainActor
    private func launchToday(at instant: String) -> XCUIApplication {
        let language = environment["KINETFOLD_LANGUAGE"] ?? "en"
        let region = language == "de" ? "de_DE" : "en_US"
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", region]
        app.launchArguments += [
            "-KinetfoldInMemoryStore", "-KinetfoldSampleData", "-KinetfoldSampleSchedule",
            "-KinetfoldSimulatedNow", instant,
        ]
        app.launchEnvironment["TZ"] = "Europe/Berlin"
        if let size = environment["KINETFOLD_CONTENT_SIZE"] {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        XCUIDevice.shared.appearance =
            environment["KINETFOLD_APPEARANCE"] == "dark" ? .dark : .light
        app.launch()
        return app
    }

    @MainActor
    private func openEditor(of name: String, app: XCUIApplication, detail: String?) {
        let row = app.staticTexts[name]
        // Rows below the screen are only created when scrolled to.
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap()
        let edit = app.buttons["edit-workout"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        if let detail { capture(detail) }
        edit.tap()
        XCTAssertTrue(app.buttons["save-workout"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func closeEditor(_ app: XCUIApplication) {
        app.buttons["cancel-editor"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
