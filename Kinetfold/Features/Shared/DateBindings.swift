import SwiftUI

// `DatePicker` works on `Date`, an instant. Scheduled days and times are civil values
// (`LocalDate`, `LocalTime`), so these bindings convert in the device's time zone at the
// moment the user picks: the stored value never depends on where the device was.

extension Binding where Value == LocalDate {
    /// The day as the start of that day, for a `DatePicker` showing `.date`.
    var asDate: Binding<Date> {
        Binding<Date> {
            wrappedValue.startOfDay(in: .autoupdatingCurrent)
        } set: { date in
            wrappedValue = LocalDate(date, in: .autoupdatingCurrent)
        }
    }
}

extension Binding where Value == LocalTime {
    /// The time on `day`, for a `DatePicker` showing `.hourAndMinute`.
    func asDate(on day: LocalDate) -> Binding<Date> {
        Binding<Date> {
            wrappedValue.resolved(on: day, in: .autoupdatingCurrent)
        } set: { date in
            let components = Calendar.autoupdatingCurrent.dateComponents(
                [.hour, .minute], from: date)
            if let time = LocalTime(hour: components.hour ?? 0, minute: components.minute ?? 0) {
                wrappedValue = time
            }
        }
    }
}

extension LocalDate {
    /// The range of days a date picker offers for scheduling.
    static var schedulingRange: ClosedRange<Date> {
        let calendar = Calendar.autoupdatingCurrent
        let now = Date.now
        let start = calendar.date(byAdding: .year, value: -5, to: now) ?? now
        let end = calendar.date(byAdding: .year, value: 5, to: now) ?? now
        return start...end
    }
}
