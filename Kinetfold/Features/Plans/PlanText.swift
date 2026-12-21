import SwiftUI

// Texts for training plans, shared by the plan screens.

extension PlanPhase {
    var title: LocalizedStringResource {
        switch self {
        case .upcoming: "Upcoming"
        case .current: "Current"
        case .ended: "Ended"
        }
    }
}

extension ISOWeekday {
    /// The weekday's name in `locale`, for example "Monday" or "Montag".
    nonisolated func name(in locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar.standaloneWeekdaySymbols[calendarWeekday - 1]
    }

    /// The seven weekdays, starting with `self`.
    nonisolated var week: [ISOWeekday] {
        (0..<7).map { ISOWeekday(rawValue: (rawValue - 1 + $0) % 7 + 1) ?? .monday }
    }
}

enum PlanText {
    /// "Dec 21, 2026 – Mar 14, 2027", in the user's locale.
    static func period(_ start: LocalDate, _ end: LocalDate) -> String {
        let from = start.startOfDay(in: .autoupdatingCurrent)
        let to = end.startOfDay(in: .autoupdatingCurrent)
        return (from..<max(from, to).addingTimeInterval(1)).formatted(
            .interval.day().month(.abbreviated).year())
    }

    /// "Every week" or "4-week cycle".
    static func cycle(_ weeks: Int) -> LocalizedStringResource {
        weeks <= 1 ? "Repeats every week" : "Repeats a \(weeks)-week cycle"
    }

    /// Why a draft cannot be saved, one line each.
    static func message(for issue: PlanDraft.Issue) -> LocalizedStringResource {
        switch issue {
        case .emptyName:
            "Give the plan a name."
        case .invalidPattern(let issues):
            if issues.contains(where: { $0.code == .invertedRange }) {
                "The last day is before the first day."
            } else if issues.contains(where: { $0.code == .valueTooLarge }) {
                "A plan can last at most two years."
            } else {
                "A plan repeats a cycle of 1 to 52 weeks."
            }
        case .missingTemplate:
            "Choose a workout for every workout entry."
        case .templateNotFound:
            "A workout in the plan no longer exists. Choose another one."
        case .unreadableTemplate:
            "A chosen workout can’t be read. Choose another one."
        }
    }
}

/// A rest day in a plan's rows, styled like the calendar's rest day rows: the symbol in
/// `.secondary`, not in the accent color.
struct RestDayLabel: View {
    var body: some View {
        Label {
            Text("Rest Day")
        } icon: {
            Image(systemName: "moon.zzz").foregroundStyle(.secondary)
        }
    }
}
