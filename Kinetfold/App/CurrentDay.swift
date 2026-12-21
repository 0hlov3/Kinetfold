import Foundation
import SwiftUI

/// The day the app treats as today, kept current while the app runs.
///
/// Today, the calendar's markers, and the "missed" status must agree on what today is,
/// so the whole app reads one value: `RootView` puts `today` into the environment.
///
/// It changes:
/// - at the start of the next day, while the app stays in the foreground
///   (`followDayChanges`, which sleeps until then);
/// - when the system reports a significant time change (midnight, a time zone change,
///   a daylight saving transition, a manual clock change);
/// - when the app becomes active again.
///
/// `clock` and `timeZone` are the test seam: tests and UI tests pass a clock that they
/// control, so a real day transition can be observed without waiting for midnight.
@Observable
final class CurrentDay {
    private(set) var today: LocalDate

    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let timeZone: () -> TimeZone

    init(
        clock: @escaping () -> Date = { .now },
        timeZone: @escaping () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.clock = clock
        self.timeZone = timeZone
        today = LocalDate(clock(), in: timeZone())
    }

    /// The current instant by this object's clock.
    var now: Date { clock() }

    /// Recomputes today. Returns whether it changed.
    @discardableResult
    func refresh() -> Bool {
        let current = LocalDate(clock(), in: timeZone())
        guard current != today else { return false }
        today = current
        return true
    }

    /// The time until the next day begins, by this object's clock and time zone.
    var intervalUntilNextDay: TimeInterval {
        let now = clock()
        return max(0, LocalDate.startOfNextDay(after: now, in: timeZone()).timeIntervalSince(now))
    }

    /// Refreshes `today` at the start of every day until the calling task is cancelled.
    ///
    /// Run it from `.task`: SwiftUI cancels the task when the view goes away. The sleep
    /// ends a moment after midnight; if the app was suspended past midnight, it ends as
    /// soon as the app runs again.
    func followDayChanges() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(intervalUntilNextDay + 0.5))
            } catch {
                return  // cancelled
            }
            refresh()
        }
    }
}

extension EnvironmentValues {
    /// The current day (see `CurrentDay`). Views that need "today" read this instead of
    /// asking the clock, so they all agree, and previews can set it.
    @Entry var today = LocalDate(.now, in: .autoupdatingCurrent)
}

#if DEBUG
    extension CurrentDay {
        /// The launch argument that starts the app's clock at a given instant, for UI
        /// tests: `-KinetfoldSimulatedNow 2026-12-21T23:59:50+01:00`. The clock then runs
        /// at normal speed from there.
        nonisolated static let simulatedNowArgument = "-KinetfoldSimulatedNow"

        /// A clock that starts at the instant given with `simulatedNowArgument`, or `nil`
        /// if the argument is absent or not an ISO 8601 date and time.
        static func simulatedClock(arguments: [String]) -> (() -> Date)? {
            guard let index = arguments.firstIndex(of: simulatedNowArgument),
                arguments.indices.contains(index + 1),
                let start = try? Date(arguments[index + 1], strategy: .iso8601)
            else { return nil }
            let offset = start.timeIntervalSinceNow
            return { Date.now.addingTimeInterval(offset) }
        }
    }
#endif
