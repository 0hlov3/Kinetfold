import XCTest

/// Xcode's accessibility audit (labels, hit regions, contrast, Dynamic Type, traits) on
/// the planner's screens. It does not replace navigating with VoiceOver, but it catches
/// unlabeled controls and clipped text automatically.
final class AccessibilityAuditUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = true  // list every finding, not only the first
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments += [
            "-KinetfoldInMemoryStore", "-KinetfoldDisableAnimations", "-KinetfoldSampleData",
            "-KinetfoldSampleSchedule", "-KinetfoldSimulatedNow", "2026-12-24T10:00:00+01:00",
        ]
        app.launchEnvironment["TZ"] = "Europe/Berlin"
        app.launch()
        app.tabBars.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["week-title"].waitForExistence(timeout: 10))
        return app
    }

    /// The audits that hold for this app's own views. Contrast and Dynamic Type are left
    /// out: they flag the system's own styles the design uses on purpose (`.secondary`
    /// text, section headers and footers, Liquid Glass toolbar buttons, text under the
    /// tab bar) and `UICalendarView`'s fixed-size day numbers. Those are checked in
    /// screenshots at the largest text size instead (see docs/design.md).
    private let auditTypes: XCUIAccessibilityAuditType = [
        .hitRegion, .sufficientElementDescription, .trait,
    ]

    @MainActor
    private func audit(_ app: XCUIApplication, _ screen: String) throws {
        try app.performAccessibilityAudit(for: auditTypes) { issue in
            XCTFail(
                "\(screen): \(issue.compactDescription) — \(issue.element?.debugDescription ?? "?")"
            )
            return true  // reported above, with the screen
        }
    }

    @MainActor
    func testPlannerScreens() throws {
        let app = launch()
        try audit(app, "calendar-week")

        app.segmentedControls.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["month-calendar"].waitForExistence(timeout: 5))
        try audit(app, "calendar-month")
        app.segmentedControls.buttons.element(boundBy: 0).tap()

        let row = app.buttons.matching(identifier: "calendar-occurrence").firstMatch
        row.tap()
        XCTAssertTrue(app.buttons["occurrence-actions"].waitForExistence(timeout: 5))
        try audit(app, "occurrence-detail")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()

        app.buttons["training-plans"].tap()
        XCTAssertTrue(app.buttons["plan-row"].firstMatch.waitForExistence(timeout: 5))
        try audit(app, "plans-list")
        app.buttons["plan-row"].firstMatch.tap()
        XCTAssertTrue(app.buttons["plan-edit"].waitForExistence(timeout: 5))
        try audit(app, "plan-detail")
        app.buttons["plan-edit"].tap()
        XCTAssertTrue(app.textFields["plan-name"].waitForExistence(timeout: 5))
        try audit(app, "plan-editor")
    }
}
