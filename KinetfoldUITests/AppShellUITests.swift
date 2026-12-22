import XCTest

/// Smoke test: the app launches and every tab can be opened.
///
/// UI tests use XCTest because Swift Testing does not support UI automation.
final class AppShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testEveryTabOpens() {
        let app = XCUIApplication()
        // Run in English so the test can find elements by their visible labels.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        // Use a throwaway in-memory store instead of the simulator's app data
        // (`StoreLocation.inMemoryArgument`; UI tests cannot import the app module).
        app.launchArguments += ["-KinetfoldInMemoryStore"]
        app.launch()

        for title in ["Calendar", "Workouts", "History", "Today"] {
            let tabButton = app.tabBars.buttons[title]
            XCTAssertTrue(tabButton.waitForExistence(timeout: 5), "Missing tab \(title)")
            tabButton.tap()

            XCTAssertTrue(
                app.navigationBars[title].waitForExistence(timeout: 5),
                "Tab \(title) did not show its navigation title")
        }
    }
}
