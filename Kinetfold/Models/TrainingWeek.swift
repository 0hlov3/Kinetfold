import Foundation

/// The calendar week that contains a given date.
///
/// Training plans are organized in weeks, so this is the first piece of domain logic.
/// The first weekday comes from the calendar: Monday in Germany, Sunday in the US.
///
/// The target isolates declarations to the main actor by default
/// (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`). This type is pure value logic with no
/// UI state, so it opts out with `nonisolated`, which lets any thread or task use it.
nonisolated struct TrainingWeek: Hashable, Sendable {
    /// From the start of the first day up to, but not including, the start of the
    /// following week.
    let interval: DateInterval

    private let calendar: Calendar

    init(containing date: Date, calendar: Calendar) {
        // `dateInterval(of:for:)` only returns nil for components that have no
        // interval, which `.weekOfYear` always has.
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: date) else {
            preconditionFailure("Calendar \(calendar.identifier) has no week interval")
        }
        self.interval = interval
        self.calendar = calendar
    }

    /// The start of each day of the week, in order.
    var days: [Date] {
        (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: interval.start)
        }
    }

    /// The start of the first day of the week.
    var firstDay: Date { interval.start }

    /// The start of the last day of the week.
    var lastDay: Date { days.last ?? interval.start }

    /// Whether `date` falls within this week.
    func contains(_ date: Date) -> Bool {
        interval.start <= date && date < interval.end
    }
}
