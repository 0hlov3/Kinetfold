import XCTest

/// Training plans, reached from the Calendar tab, against the sample schedule: the
/// "Base Block" plan from Monday 21 December 2026 for four weeks, with the app's clock
/// on that Monday at 10:00 in Berlin.
final class PlanUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(now: String = "2026-12-21T10:00:00+01:00") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += [
            "-KinetfoldInMemoryStore", "-KinetfoldDisableAnimations", "-KinetfoldSampleData",
            "-KinetfoldSampleSchedule", "-KinetfoldSimulatedNow", now,
        ]
        app.launchEnvironment["TZ"] = "Europe/Berlin"
        app.launch()
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.navigationBars["Calendar"].waitForExistence(timeout: 10))
        return app
    }

    /// A text whose label contains `text`; rows built with `LabeledContent` read as one
    /// element, for example "Status, Ended".
    @MainActor
    private func text(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func openBaseBlock(_ app: XCUIApplication) {
        app.buttons["training-plans"].tap()
        XCTAssertTrue(app.navigationBars["Training Plans"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Current"].exists)
        app.buttons.matching(identifier: "plan-row").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Base Block"].waitForExistence(timeout: 5))
    }

    /// Editing the pattern and cancelling changes nothing.
    @MainActor
    func testCancellingAPlanEditKeepsThePlan() {
        let app = launch()
        openBaseBlock(app)
        XCTAssertTrue(text(app, containing: "Every Week").exists)

        app.buttons["plan-edit"].tap()
        let name = app.textFields["plan-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(" 2")
        app.buttons["Cancel"].firstMatch.tap()
        let discard = app.buttons["Discard Changes"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(app.navigationBars["Base Block"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Base Block 2"].exists)
    }

    /// A weekly plan with a two-week cycle: preview first, then save, and its workouts
    /// appear in the calendar.
    @MainActor
    func testCreatingAMultiWeekPlan() {
        let app = launch()
        app.buttons["calendar-add"].tap()
        app.buttons["new-plan-from-calendar"].tap()
        let name = app.textFields["plan-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Strength")

        // Two weeks; week 1 gets BodyPump on Wednesday.
        app.steppers["plan-cycle"].buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["2-Week Cycle"].exists)
        let add = app.buttons["plan-add-3"]
        for _ in 0..<6 where !add.isHittable { app.swipeUp() }
        add.tap()
        app.buttons["Workout"].tap()
        app.buttons["workout-picker"].tap()
        app.buttons["Thursday BodyPump"].tap()
        app.navigationBars["Workout"].buttons["BackButton"].tap()
        let slot = app.buttons.matching(identifier: "plan-slot")
            .matching(NSPredicate(format: "label CONTAINS 'Thursday BodyPump'")).firstMatch
        for _ in 0..<6 where !slot.exists { app.swipeUp() }
        XCTAssertTrue(slot.exists)

        // In the United States weeks start on Sunday, so the new plan starts on Sunday
        // 27 December and runs for twelve weeks: BodyPump on the Wednesdays of weeks 1,
        // 3, 5, …, six times, the first on 30 December.
        let preview = app.buttons["plan-preview"]
        for _ in 0..<6 where !preview.isHittable { app.swipeUp() }
        preview.tap()
        XCTAssertTrue(app.staticTexts["6 scheduled"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Wednesday, December 30"].exists)
        XCTAssertFalse(app.staticTexts["Wednesday, January 6"].exists)
        app.navigationBars["Preview"].buttons["BackButton"].tap()

        app.buttons["plan-save"].tap()
        XCTAssertTrue(app.navigationBars["Calendar"].waitForExistence(timeout: 5))
        app.buttons["next-week"].tap()
        let pump = app.buttons.matching(identifier: "calendar-occurrence")
            .matching(NSPredicate(format: "label CONTAINS 'Thursday BodyPump'"))
        for _ in 0..<4 where !pump.firstMatch.exists { app.swipeUp() }
        XCTAssertTrue(pump.firstMatch.waitForExistence(timeout: 5))
        pump.firstMatch.tap()
        XCTAssertTrue(app.buttons["occurrence-plan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["occurrence-plan"].label.contains("Strength"))
        // The link opens the plan, where the pattern is edited.
        app.buttons["occurrence-plan"].tap()
        XCTAssertTrue(app.buttons["plan-edit"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Strength"].exists)
    }

    /// Ending the running plan on Thursday shows what stays scheduled, and afterwards
    /// the plan can be archived; deleting asks first. (On the plan's first day it could
    /// not end before today, so it would still be running.)
    @MainActor
    func testEndingArchivingAndDeletingAPlan() {
        let app = launch(now: "2026-12-24T10:00:00+01:00")
        openBaseBlock(app)

        let end = app.buttons["plan-end"]
        for _ in 0..<6 where !end.isHittable { app.swipeUp() }
        XCTAssertFalse(app.buttons["plan-archive"].exists)
        end.tap()
        XCTAssertTrue(app.navigationBars["End Plan"].waitForExistence(timeout: 5))
        // The plan ends yesterday. Today's workout is completed, so it stays as recorded;
        // the untouched ones from today on are removed.
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Stay Scheduled'"))
                .firstMatch.exists)
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'removed'")).firstMatch
                .exists)
        app.buttons["plan-change-confirm"].tap()

        XCTAssertTrue(app.navigationBars["Base Block"].waitForExistence(timeout: 5))
        XCTAssertTrue(text(app, containing: "Ended").waitForExistence(timeout: 5))
        let archive = app.buttons["plan-archive"]
        for _ in 0..<6 where !archive.isHittable { app.swipeUp() }
        archive.tap()
        XCTAssertTrue(app.navigationBars["Archive Plan"].waitForExistence(timeout: 5))
        app.buttons["plan-change-confirm"].tap()
        XCTAssertTrue(text(app, containing: "Archived").waitForExistence(timeout: 5))

        let delete = app.buttons["plan-delete"]
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        let confirm = app.buttons["confirm-delete-plan"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Training Plans"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No Training Plans"].waitForExistence(timeout: 5))
    }

    /// Editing a workout from the library asks whether its scheduled workouts get the
    /// new version. "Template only" leaves them as they were; the workout's menu can
    /// bring the new version to them later.
    @MainActor
    func testUpdatingATemplateAndItsScheduledWorkouts() {
        let app = launch()
        app.tabBars.buttons.element(boundBy: 2).tap()
        let intervals = app.staticTexts["5 × 1000 m Intervals"]
        XCTAssertTrue(intervals.waitForExistence(timeout: 5))
        intervals.tap()
        app.buttons["edit-workout"].tap()
        let name = app.textFields["workout-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        // Where the cursor lands depends on the tap; the name only has to change.
        name.tap()
        name.typeText(" Plus ")
        app.buttons["save-workout"].tap()

        // Four Thursdays of the plan use it.
        let withScheduled = app.buttons["update-template-and-scheduled"].firstMatch
        XCTAssertTrue(withScheduled.waitForExistence(timeout: 5))
        XCTAssertEqual(withScheduled.label, "Update Template and 4 Scheduled Workouts")
        app.buttons["update-template-only"].firstMatch.tap()
        XCTAssertTrue(app.buttons["edit-workout"].waitForExistence(timeout: 5))

        // The scheduled Thursday still has the previous version.
        app.tabBars.buttons.element(boundBy: 1).tap()
        let rows = app.buttons.matching(identifier: "calendar-occurrence")
        let old = rows.matching(NSPredicate(format: "label BEGINSWITH '5 × 1000 m Intervals,'"))
            .firstMatch
        for _ in 0..<4 where !old.exists { app.swipeUp() }
        XCTAssertTrue(old.exists)

        // Bring the new version to them from the workout's menu.
        app.tabBars.buttons.element(boundBy: 2).tap()
        app.buttons["workout-actions"].tap()
        app.buttons["apply-template"].tap()
        let confirm = app.buttons["confirm-apply-template"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertEqual(confirm.label, "Update 4 Scheduled Workouts")
        confirm.tap()

        app.tabBars.buttons.element(boundBy: 1).tap()
        let updated = rows.matching(NSPredicate(format: "label CONTAINS 'Plus'"))
            .firstMatch
        for _ in 0..<4 where !updated.exists { app.swipeUp() }
        XCTAssertTrue(updated.exists)
        XCTAssertFalse(old.exists)
    }
}
