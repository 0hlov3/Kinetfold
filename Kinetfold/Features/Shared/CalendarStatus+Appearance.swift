import SwiftUI

/// How a scheduled workout's status is shown: always a symbol and a word together, in
/// `.secondary` style, so the status never depends on color and never competes with the
/// activity colors.
extension CalendarStatus {
    var title: LocalizedStringResource {
        switch self {
        case .planned: "Planned"
        case .missed: "Missed"
        case .skipped: "Skipped"
        case .cancelled: "Cancelled"
        case .inProgress: "In Progress"
        case .completed: "Completed"
        case .rest: "Rest Day"
        }
    }

    var systemImage: String {
        switch self {
        case .planned: "circle"
        case .missed: "exclamationmark.circle"
        case .skipped: "forward.end"
        case .cancelled: "xmark.circle"
        case .inProgress: "play.circle"
        case .completed: "checkmark.circle"
        case .rest: "moon.zzz"
        }
    }
}

extension LocalDate {
    /// The day as text for the user, in their locale and calendar, for example
    /// "Monday, December 21". Stored dates stay Gregorian; only the display follows the
    /// user's settings.
    func formatted(_ style: Date.FormatStyle) -> String {
        startOfDay(in: .autoupdatingCurrent).formatted(style)
    }
}

extension LocalTime {
    /// The time as text for the user, for example "7:00 AM" or "07:00", on `day` in the
    /// current time zone (planned times float with the device's time zone).
    func formatted(on day: LocalDate) -> String {
        resolved(on: day, in: .autoupdatingCurrent).formatted(date: .omitted, time: .shortened)
    }
}
