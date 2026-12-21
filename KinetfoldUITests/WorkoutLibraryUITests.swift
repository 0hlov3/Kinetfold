import XCTest

/// Critical flows of the workout library and editors, against an in-memory store.
final class WorkoutLibraryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Helpers

    @MainActor
    private func launch(sampleData: Bool = false, language: String = "en") -> XCUIApplication {
        let app = XCUIApplication()
        let region = language == "de" ? "de_DE" : "en_US"
        app.launchArguments += ["-AppleLanguages", "(\(language))", "-AppleLocale", region]
        app.launchArguments += ["-KinetfoldInMemoryStore"]
        if sampleData { app.launchArguments += ["-KinetfoldSampleData"] }
        app.launch()
        // The Workouts tab, found by position so the test also works in German.
        app.tabBars.buttons.element(boundBy: 2).tap()
        return app
    }

    @MainActor
    private func newWorkout(_ activity: String, in app: XCUIApplication) {
        app.buttons["new-workout"].firstMatch.tap()
        let item = app.buttons["new-\(activity)"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.tap()
        XCTAssertTrue(app.buttons["save-workout"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func type(_ text: String, into element: XCUIElement, replacing: Bool = false) {
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        if replacing {
            // Number fields are right-aligned: tapping their right edge puts the cursor
            // after the text.
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        } else {
            element.tap()
        }
        if replacing, let value = element.value as? String, !value.isEmpty {
            element.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count))
        }
        element.typeText(text)
    }

    @MainActor
    private func addExercise(
        _ name: String, weight: String? = nil, in app: XCUIApplication
    ) {
        app.buttons["add-exercise"].tap()
        type(name, into: app.textFields["exercise-name"])
        if let weight {
            app.switches["toggle-weight"].switches.firstMatch.tap()
            type(weight, into: app.textFields["field-weight"])
        }
        app.buttons["done-exercise"].tap()
        XCTAssertTrue(app.buttons["add-exercise"].waitForExistence(timeout: 5))
    }

    /// Reads the row's whole text, wherever the label sits.
    @MainActor
    private func cell(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    // MARK: Strength

    @MainActor
    func testCreateAndEditStrengthWorkout() {
        let app = launch()
        newWorkout("strength", in: app)
        type("Leg Day", into: app.textFields["workout-name"])
        addExercise("Squat", weight: "82.5", in: app)
        addExercise("Lunge", in: app)
        app.buttons["save-workout"].tap()

        // The library shows the new workout with its summary.
        XCTAssertTrue(app.staticTexts["Leg Day"].waitForExistence(timeout: 5))
        XCTAssertTrue(cell(containing: "2 exercises · 6 sets", in: app).exists)

        // Edit: reorder, then edit the exercise that is now first.
        app.staticTexts["Leg Day"].tap()
        XCTAssertTrue(cell(containing: "82.5 kg", in: app).waitForExistence(timeout: 5))
        app.buttons["edit-workout"].tap()
        let squat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Squat'")).firstMatch
        XCTAssertTrue(squat.waitForExistence(timeout: 5))
        squat.press(forDuration: 1.2)
        app.buttons["Move Down"].tap()

        let lunge = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lunge'")).firstMatch
        XCTAssertTrue(lunge.waitForExistence(timeout: 5))
        XCTAssertLessThan(lunge.frame.minY, squat.frame.minY, "Lunge should be first now")
        lunge.tap()
        app.steppers["exercise-sets"].buttons.element(boundBy: 1).tap()  // 3 → 4 sets
        app.buttons["done-exercise"].tap()
        app.buttons["save-workout"].tap()

        // The edit went to Lunge, not to Squat, which took its old position.
        XCTAssertTrue(app.buttons["edit-workout"].waitForExistence(timeout: 5))
        XCTAssertTrue(cell(containing: "Lunge, 4 sets of 10 repetitions", in: app).exists)
        XCTAssertTrue(cell(containing: "Squat, 3 sets of 10 repetitions", in: app).exists)
    }

    /// German input: decimal comma for weights.
    @MainActor
    func testGermanDecimalWeight() {
        let app = launch(language: "de")
        newWorkout("strength", in: app)
        type("Beine", into: app.textFields["workout-name"])
        addExercise("Ausfallschritt", weight: "12,5", in: app)
        app.buttons["save-workout"].tap()
        app.staticTexts["Beine"].tap()
        XCTAssertTrue(cell(containing: "12,5 kg", in: app).waitForExistence(timeout: 5))
    }

    // MARK: Cancelling and validation

    @MainActor
    func testCancellingDiscardsNestedAndTopLevelChanges() {
        let app = launch()
        newWorkout("strength", in: app)
        type("Push Day", into: app.textFields["workout-name"])

        // Nested: a new exercise that is cancelled is not added.
        app.buttons["add-exercise"].tap()
        type("Bench Press", into: app.textFields["exercise-name"])
        app.buttons["cancel-exercise"].tap()
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(app.buttons["add-exercise"].waitForExistence(timeout: 5))
        XCTAssertFalse(cell(containing: "Bench Press", in: app).exists)

        // Top level: nothing is saved.
        app.buttons["cancel-editor"].tap()
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(app.staticTexts["No Workouts"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCancellingAnEditKeepsTheStoredWorkout() {
        let app = launch(sampleData: true)
        app.staticTexts["Zone 2 Run"].tap()
        app.buttons["edit-workout"].tap()
        type(" Changed", into: app.textFields["workout-name"])
        app.buttons["cancel-editor"].tap()
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(app.navigationBars["Zone 2 Run"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSavingWithoutNameShowsProblem() {
        let app = launch()
        newWorkout("running", in: app)
        app.buttons["save-workout"].tap()
        XCTAssertTrue(app.staticTexts["Enter a name for the workout."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["save-workout"].exists, "The editor stays open")
    }

    /// The value in a field that still has focus is the one saved.
    @MainActor
    func testSavingWhileANumberFieldIsFocused() {
        let app = launch()
        newWorkout("custom", in: app)
        type("Yoga Flow", into: app.textFields["workout-name"])
        type("Yoga", into: app.textFields["custom-activity-name"])
        type("45", into: app.textFields["minutes-plannedDuration"], replacing: true)
        app.buttons["save-workout"].tap()
        XCTAssertTrue(cell(containing: "Yoga · 45 min", in: app).waitForExistence(timeout: 5))
    }

    /// Invalid text in a number field is reported, not replaced by the earlier value.
    @MainActor
    func testInvalidNumberIsNotSaved() {
        let app = launch()
        newWorkout("custom", in: app)
        type("Archery", into: app.textFields["workout-name"])
        type("Archery", into: app.textFields["custom-activity-name"])
        type("4x", into: app.textFields["minutes-plannedDuration"], replacing: true)
        app.buttons["save-workout"].tap()
        XCTAssertTrue(
            cell(containing: "Enter a number", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["save-workout"].exists)
    }

    // MARK: Library

    @MainActor
    func testSearchFilterArchiveAndRestore() {
        let app = launch(sampleData: true)
        XCTAssertTrue(app.staticTexts["Zone 2 Run"].waitForExistence(timeout: 5))

        // Search.
        app.swipeDown()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("zone")
        XCTAssertTrue(app.staticTexts["Zone 2 Run"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Full Body"].exists)
        app.buttons["Close"].firstMatch.tap()

        // Filter by activity.
        app.buttons["activity-filter"].tap()
        app.buttons["Strength"].tap()
        XCTAssertTrue(app.staticTexts["Full Body"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Zone 2 Run"].exists)
        app.buttons["activity-filter"].tap()
        app.buttons["All Activities"].tap()

        // Archive by swiping, then restore from the archive.
        let row = app.staticTexts["Zone 2 Run"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeLeft()
        app.buttons["Archive"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
        let archived = cell(containing: "Archived", in: app)
        for _ in 0..<3 where !archived.isHittable { app.swipeUp() }
        archived.tap()
        XCTAssertTrue(app.staticTexts["Zone 2 Run"].waitForExistence(timeout: 5))
        app.staticTexts["Zone 2 Run"].swipeLeft()
        app.buttons["Restore"].tap()
        XCTAssertTrue(app.staticTexts["No Archived Workouts"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Zone 2 Run"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDuplicateAndDelete() {
        let app = launch(sampleData: true)
        let row = app.staticTexts["Archery Practice"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.swipeRight()
        app.buttons["Duplicate"].tap()
        let copy = app.staticTexts["Archery Practice Copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))

        copy.tap()
        app.buttons["workout-actions"].tap()
        app.buttons["Delete"].tap()
        app.buttons["Delete Workout"].tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.exists)
    }
}
