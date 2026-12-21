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
        XCTAssertTrue(app.buttons["calendar-occurrence"].firstMatch.waitForExistence(timeout: 10))
        capture("calendar-1-week")
        app.swipeUp()
        capture("calendar-2-week-scrolled")
        app.swipeDown()
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["month-calendar"].waitForExistence(timeout: 5))
        capture("calendar-3-month")
        app.swipeUp()
        capture("calendar-4-month-day")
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
