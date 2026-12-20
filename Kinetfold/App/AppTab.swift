import Foundation

/// The top-level sections of the app, shown as tabs.
///
/// The raw values are persisted with `@SceneStorage` to restore the selected tab, so
/// treat them as stable identifiers: renaming a case is fine, changing its raw value
/// resets the user's saved selection.
enum AppTab: String, CaseIterable, Identifiable {
    case today
    case plans
    case workouts
    case history

    var id: Self { self }

    /// The localized tab title. `LocalizedStringResource` defers the lookup to the
    /// String Catalog until the text is displayed, in the user's language.
    var title: LocalizedStringResource {
        switch self {
        case .today: "Today"
        case .plans: "Plans"
        case .workouts: "Workouts"
        case .history: "History"
        }
    }

    /// The SF Symbol shown in the tab bar.
    var systemImage: String {
        switch self {
        case .today: "calendar.day.timeline.left"
        case .plans: "list.bullet.rectangle"
        case .workouts: "figure.run"
        case .history: "chart.line.uptrend.xyaxis"
        }
    }
}
