import Foundation

/// The top-level sections of the app, shown as tabs.
///
/// The raw values are persisted with `@SceneStorage` to restore the selected tab, so
/// treat them as stable identifiers: renaming a case is fine, changing its raw value
/// resets the user's saved selection.
enum AppTab: String, CaseIterable, Identifiable {
    case today
    /// The schedule, with the training plans one level down. It was called Plans until
    /// Phase 4; the raw value stays, so a saved selection survives.
    case calendar = "plans"
    case workouts
    case history

    var id: Self { self }

    /// The localized tab title. `LocalizedStringResource` defers the lookup to the
    /// String Catalog until the text is displayed, in the user's language.
    var title: LocalizedStringResource {
        switch self {
        case .today: "Today"
        case .calendar: "Calendar"
        case .workouts: "Workouts"
        case .history: "History"
        }
    }

    /// The SF Symbol shown in the tab bar.
    var systemImage: String {
        switch self {
        case .today: "calendar.day.timeline.left"
        case .calendar: "calendar"
        case .workouts: "figure.run"
        case .history: "chart.line.uptrend.xyaxis"
        }
    }
}
