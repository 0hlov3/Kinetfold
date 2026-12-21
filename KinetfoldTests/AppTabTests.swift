import Testing
import UIKit

@testable import Kinetfold

/// `AppTab` is main-actor isolated, like all app types by default, so the tests that
/// use it run on the main actor too.
@MainActor
struct AppTabTests {
    /// The raw values are persisted in scene storage. Changing one silently resets the
    /// user's saved tab selection, so this test makes the change deliberate.
    @Test func rawValuesAreStable() {
        #expect(AppTab.allCases.map(\.rawValue) == ["today", "plans", "workouts", "history"])
    }

    /// A misspelled SF Symbol name does not fail the build; the tab just shows no icon.
    @Test(arguments: AppTab.allCases)
    func systemImageExists(tab: AppTab) {
        #expect(UIImage(systemName: tab.systemImage) != nil)
    }
}
