import XCTest

/// The Today tab against the sample schedule (`SampleWorkouts.insertSchedule`), with the
/// app's clock started at a chosen instant (`-KinetfoldSimulatedNow`).
///
/// The sample plan, in the week of Monday 21 December 2026: Monday has Zone 2 Run
/// (07:00, completed) and Full Body (18:30), Tuesday is a rest day, Wednesday is free,
/// Thursday has 5 × 1000 m Intervals.
final class TodayUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(
        at instant: String, language: String = "en", contentSize: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        let region = language == "de" ? "de_DE" : "en_US"
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", region]
        app.launchArguments += [
            "-KinetfoldInMemoryStore", "-KinetfoldDisableAnimations", "-KinetfoldSampleData",
            "-KinetfoldSampleSchedule", "-KinetfoldSimulatedNow", instant,
        ]
        // Days are computed in the device's time zone; fix it so the instants above
        // fall on the intended days.
        app.launchEnvironment["TZ"] = "Europe/Berlin"
        if let contentSize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSize]
        }
        app.launch()
        XCTAssertTrue(
            app.navigationBars[language == "de" ? "Heute" : "Today"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    func testWorkoutsAppearInTheirPlannedOrderWithTheirStatus() {
        let app = launch(at: "2026-12-21T10:00:00+01:00")

        let rows = app.buttons.matching(identifier: "today-workout")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 2)
        let run = rows.element(boundBy: 0)
        let strength = rows.element(boundBy: 1)
        XCTAssertTrue(run.label.contains("Zone 2 Run"), run.label)
        XCTAssertTrue(run.label.contains("Completed"), run.label)
        XCTAssertTrue(strength.label.contains("Full Body"), strength.label)
        XCTAssertTrue(strength.label.contains("Planned"), strength.label)
        XCTAssertLessThan(run.frame.minY, strength.frame.minY)

        strength.tap()
        XCTAssertTrue(app.navigationBars["Full Body"].waitForExistence(timeout: 5))
        // `LabeledContent` reads label and value as one element: "Plan, Base Block".
        let plan = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Base Block"))
        XCTAssertTrue(plan.firstMatch.exists)
    }

    @MainActor
    func testRestDayShowsTheNextWorkout() {
        let app = launch(at: "2026-12-22T10:00:00+01:00")
        XCTAssertTrue(app.staticTexts["Rest Day"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["today-workout"].exists)

        let next = app.buttons["next-workout"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.label.contains("5 × 1000 m Intervals"), next.label)
        next.tap()
        XCTAssertTrue(app.navigationBars["5 × 1000 m Intervals"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFreeDayIsNotARestDay() {
        let app = launch(at: "2026-12-23T10:00:00+01:00")
        XCTAssertTrue(app.staticTexts["Nothing Planned Today"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Rest Day"].exists)
        XCTAssertTrue(app.buttons["next-workout"].label.contains("Intervals"))
    }

    /// The app stays in the foreground across midnight: Today moves from Monday's
    /// workouts to Tuesday's rest day by itself.
    @MainActor
    func testTodayMovesToTheNextDayAtMidnight() {
        let app = launch(at: "2026-12-21T23:59:50+01:00")
        XCTAssertTrue(app.buttons["today-workout"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Rest Day"].exists)

        XCTAssertTrue(app.staticTexts["Rest Day"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["today-workout"].exists)
    }

    @MainActor
    func testGermanToday() {
        let app = launch(at: "2026-12-22T10:00:00+01:00", language: "de")
        XCTAssertTrue(app.staticTexts["Ruhetag"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars.staticTexts["Dienstag, 22. Dezember"].exists)
    }

    /// At the largest text size the empty state is taller than the screen; it scrolls,
    /// so the next workout can be reached above the tab bar.
    @MainActor
    func testEmptyStateScrollsAtTheLargestTextSize() {
        let app = launch(
            at: "2026-12-23T10:00:00+01:00",
            contentSize: "UICTContentSizeCategoryAccessibilityXXXL")
        let next = app.buttons["next-workout"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        let tabBar = app.tabBars.firstMatch
        for _ in 0..<5 where next.frame.maxY > tabBar.frame.minY {
            app.swipeUp()
        }
        XCTAssertLessThanOrEqual(next.frame.maxY, tabBar.frame.minY)
        next.tap()
        XCTAssertTrue(app.navigationBars["5 × 1000 m Intervals"].waitForExistence(timeout: 5))
    }
}
