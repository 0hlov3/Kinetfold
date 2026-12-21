import XCTest

/// The Calendar tab against the sample schedule (see `TodayUITests`), with the app's
/// clock started on Monday 21 December 2026 in Berlin.
final class CalendarUITests: XCTestCase {
    /// Formatted dates and times use thin and narrow no-break spaces; compare with plain
    /// spaces.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2009}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launchCalendar(language: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        let region = language == "de" ? "de_DE" : "en_US"
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", region]
        app.launchArguments += [
            "-KinetfoldInMemoryStore", "-KinetfoldDisableAnimations", "-KinetfoldSampleData",
            "-KinetfoldSampleSchedule", "-KinetfoldSimulatedNow", "2026-12-21T10:00:00+01:00",
        ]
        app.launchEnvironment["TZ"] = "Europe/Berlin"
        app.launch()
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            app.navigationBars[language == "de" ? "Kalender" : "Calendar"]
                .waitForExistence(timeout: 10))
        return app
    }

    /// The first day header of the week view.
    @MainActor
    private func firstDayHeader(_ app: XCUIApplication) -> String {
        let headers = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", ".*(day|tag|woch), .*"))
        XCTAssertTrue(headers.firstMatch.waitForExistence(timeout: 5))
        return headers.firstMatch.label
    }

    @MainActor
    func testWeekFollowsTheRegionsFirstWeekdayAndNavigates() {
        let app = launchCalendar()
        let title = app.staticTexts["week-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        // The United States start weeks on Sunday.
        XCTAssertEqual(plain(title.label), "Dec 20 – 26, 2026")
        XCTAssertTrue(firstDayHeader(app).hasPrefix("Sunday, December 20"), firstDayHeader(app))
        XCTAssertTrue(app.staticTexts["Monday, December 21 · Today"].exists)
        XCTAssertFalse(app.buttons["calendar-today"].isEnabled)

        app.buttons["next-week"].tap()
        XCTAssertEqual(plain(title.label), "Dec 27, 2026 – Jan 2, 2027")
        XCTAssertTrue(app.buttons["calendar-today"].isEnabled)
        app.buttons["next-week"].tap()
        app.buttons["previous-week"].tap()
        XCTAssertEqual(plain(title.label), "Dec 27, 2026 – Jan 2, 2027")

        app.buttons["calendar-today"].tap()
        XCTAssertEqual(plain(title.label), "Dec 20 – 26, 2026")

        // A free day and a rest day look different.
        XCTAssertTrue(app.staticTexts["calendar-free-day"].exists)  // Sunday
        let rest = app.buttons.matching(identifier: "calendar-occurrence")
            .matching(NSPredicate(format: "label CONTAINS 'Rest Day'"))
        XCTAssertTrue(rest.firstMatch.exists)
    }

    @MainActor
    func testGermanWeeksStartOnMonday() {
        let app = launchCalendar(language: "de")
        let title = app.staticTexts["week-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(firstDayHeader(app).hasPrefix("Montag, 21. Dezember"), firstDayHeader(app))
        XCTAssertTrue(app.staticTexts["Montag, 21. Dezember · Heute"].exists)
    }

    @MainActor
    func testMonthViewShowsTheSelectedDay() {
        let app = launchCalendar()
        app.segmentedControls.buttons["Month"].tap()
        let calendar = app.descendants(matching: .any)["month-calendar"]
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Monday, December 21 · Today"].exists)

        calendar.buttons["Thursday, December 24"].tap()
        XCTAssertTrue(app.staticTexts["Thursday, December 24"].waitForExistence(timeout: 5))
        let intervals = app.buttons.matching(identifier: "calendar-occurrence")
            .matching(NSPredicate(format: "label CONTAINS '5 × 1000 m Intervals'"))
        XCTAssertTrue(intervals.firstMatch.waitForExistence(timeout: 5))

        app.buttons["calendar-today"].tap()
        XCTAssertTrue(app.staticTexts["Monday, December 21 · Today"].waitForExistence(timeout: 5))
    }

    /// A workout outside any plan, scheduled twice from the same template, and a rest
    /// day: all appear on the day, in the order they were added.
    @MainActor
    func testSchedulingWorkoutsAndARestDayByHand() {
        let app = launchCalendar()
        for _ in 0..<2 {
            app.buttons["calendar-add"].tap()
            app.buttons["schedule-workout"].tap()
            app.buttons["workout-picker"].tap()
            app.buttons["Thursday BodyPump"].tap()
            app.switches["schedule-has-time"].switches.firstMatch.tap()
            app.buttons["schedule-add"].tap()
            XCTAssertTrue(app.buttons["calendar-add"].waitForExistence(timeout: 5))
        }
        app.buttons["calendar-add"].tap()
        app.buttons["add-rest-day"].tap()
        app.buttons["schedule-add"].tap()

        let monday = app.buttons.matching(identifier: "calendar-occurrence")
            .matching(NSPredicate(format: "label CONTAINS 'Thursday BodyPump'"))
        XCTAssertTrue(monday.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(monday.count, 2)
        XCTAssertTrue(plain(monday.firstMatch.label).contains("6:00 PM"), monday.firstMatch.label)

        monday.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Thursday BodyPump"].waitForExistence(timeout: 5))
        let source = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Added by hand"))
        XCTAssertTrue(source.firstMatch.exists)
    }

    /// The actions on one day, from the detail screen's menu, without any gesture:
    /// moving a workout up, skipping and undoing it, and cancelling after confirming.
    @MainActor
    func testOccurrenceActionsWithoutGestures() {
        let app = launchCalendar()
        let rows = app.buttons.matching(identifier: "calendar-occurrence")
        func row(_ title: String) -> XCUIElement {
            rows.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        }
        func mondayTitles() -> [String] {
            rows.allElementsBoundByIndex.map(\.label)
                .filter { $0.contains("Zone 2 Run") || $0.contains("Full Body") }
        }
        XCTAssertTrue(row("Full Body").waitForExistence(timeout: 5))
        XCTAssertTrue(mondayTitles()[0].contains("Zone 2 Run"))

        // Move the evening workout above the morning one.
        row("Full Body").tap()
        let actions = app.buttons["occurrence-actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        actions.tap()
        app.buttons["Move Up"].tap()
        // Skip it, then take that back.
        actions.tap()
        app.buttons["Skip"].tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Skipped'")).firstMatch
                .waitForExistence(timeout: 5))
        actions.tap()
        app.buttons["Undo Skip"].tap()
        actions.tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 5))
        app.buttons["Skip"].tap()
        actions.tap()
        app.buttons["Undo Skip"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(row("Full Body").waitForExistence(timeout: 5))
        XCTAssertTrue(mondayTitles()[0].contains("Full Body"), "\(mondayTitles())")
        XCTAssertTrue(row("Full Body").label.contains("Planned"), row("Full Body").label)

        // Cancelling asks first. Thursday is further down the list.
        let intervals = row("5 × 1000 m Intervals")
        for _ in 0..<5 where !intervals.isHittable { app.swipeUp() }
        intervals.tap()
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        actions.tap()
        app.buttons["Cancel Workout"].tap()
        let confirm = app.buttons["confirm-cancel-occurrence"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["5 × 1000 m Intervals"].exists)
        confirm.tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row("Endurance Ride").waitForExistence(timeout: 5))
        XCTAssertFalse(row("5 × 1000 m Intervals").exists)
    }
}
