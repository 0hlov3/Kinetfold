import SwiftUI
import UIKit

/// What the month view marks on a day: the activities of its workouts, in order, and
/// whether it is a rest day.
struct DayMarker: Hashable {
    /// The activities of the day's workouts, `nil` for a workout that cannot be read.
    var activities: [ActivityKind?] = []
    var isRest = false

    /// At most this many activity dots fit under a day.
    static let maximumDots = 3

    init(_ occurrences: [ScheduledWorkout]) {
        for occurrence in occurrences where occurrence.planningStatus != .cancelled {
            switch occurrence.kind {
            case .workout: activities.append(try? occurrence.snapshot().activity)
            case .rest: isRest = true
            case nil: activities.append(nil)
            }
        }
    }

    var isEmpty: Bool { activities.isEmpty && !isRest }
}

/// The month view: the system calendar (`UICalendarView`) with a marker under every day
/// that has something planned, and single-day selection.
///
/// SwiftUI has no month calendar that can mark individual days, so this wraps the UIKit
/// one. It brings the locale's first weekday, month and weekday names, Dynamic Type,
/// VoiceOver, and the system appearance. The markers are colored dots, one per workout
/// in its activity's color, or the rest-day symbol. They are decoration only:
/// `UICalendarView` does not read them to VoiceOver, so the selected day's list below
/// the calendar says everything they show, in words.
struct MonthCalendar: UIViewRepresentable {
    @Binding var selection: LocalDate
    /// Any day of the month shown.
    @Binding var visibleMonth: LocalDate
    let markers: [Int: DayMarker]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        // The calendar and locale are the user's (the default), so weekday order and
        // names follow the region.
        view.delegate = context.coordinator
        let selectionBehavior = UICalendarSelectionSingleDate(delegate: context.coordinator)
        view.selectionBehavior = selectionBehavior
        selectionBehavior.setSelected(components(of: selection, in: view), animated: false)
        view.visibleDateComponents = components(of: visibleMonth, in: view)
        view.accessibilityIdentifier = "month-calendar"
        context.coordinator.markers = markers
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        // Decorations are not observed: reload exactly the days whose marker changed.
        let changed = Set(coordinator.markers.keys).union(markers.keys).filter {
            coordinator.markers[$0] != markers[$0]
        }
        coordinator.markers = markers
        let days = changed.compactMap(LocalDate.init(dayKey:)).map { components(of: $0, in: view) }
        if !days.isEmpty { view.reloadDecorations(forDateComponents: days, animated: false) }

        // The selection or month changed from outside, for example with the Today button.
        if let behavior = view.selectionBehavior as? UICalendarSelectionSingleDate,
            behavior.selectedDate.flatMap({ day(of: $0, in: view) }) != selection
        {
            behavior.setSelected(components(of: selection, in: view), animated: true)
        }
        let shown = day(of: view.visibleDateComponents, in: view)
        if shown.map(CalendarGrid.month(containing:))
            != CalendarGrid.month(containing: visibleMonth)
        {
            view.setVisibleDateComponents(components(of: visibleMonth, in: view), animated: true)
        }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize, uiView: UICalendarView, context: Context
    ) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        let size = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: size.height)
    }

    // MARK: Conversions

    /// The calendar shows the user's calendar; stored days are Gregorian. Both meet at
    /// the start of the day in the current time zone.
    private func components(of day: LocalDate, in view: UICalendarView) -> DateComponents {
        Self.components(of: day, calendar: view.calendar)
    }

    private func day(of components: DateComponents, in view: UICalendarView) -> LocalDate? {
        Self.day(of: components, calendar: view.calendar)
    }

    fileprivate static func components(of day: LocalDate, calendar: Calendar) -> DateComponents {
        // Year, month, and day only: `UICalendarView` matches decorations on exactly
        // these components.
        calendar.dateComponents([.year, .month, .day], from: day.startOfDay(in: calendar.timeZone))
    }

    fileprivate static func day(of components: DateComponents, calendar: Calendar) -> LocalDate? {
        var components = DateComponents(
            era: components.era, year: components.year, month: components.month,
            day: components.day)
        components.hour = 12  // a time that exists on every day
        guard let date = calendar.date(from: components) else { return nil }
        return LocalDate(date, in: calendar.timeZone)
    }

    // MARK: Coordinator

    /// Receives the calendar's delegate callbacks, like a handler registered with a
    /// UIKit object, and writes them back into the SwiftUI state.
    final class Coordinator: NSObject, UICalendarViewDelegate,
        UICalendarSelectionSingleDateDelegate
    {
        var parent: MonthCalendar
        /// The markers the decorations currently show.
        var markers: [Int: DayMarker] = [:]

        init(_ parent: MonthCalendar) {
            self.parent = parent
        }

        func calendarView(
            _ calendarView: UICalendarView, decorationFor dateComponents: DateComponents
        ) -> UICalendarView.Decoration? {
            guard let day = MonthCalendar.day(of: dateComponents, calendar: calendarView.calendar),
                let marker = markers[day.dayKey], !marker.isEmpty
            else { return nil }
            return .customView { MarkerView(marker: marker) }
        }

        func calendarView(
            _ calendarView: UICalendarView,
            didChangeVisibleDateComponentsFrom previousDateComponents: DateComponents
        ) {
            if let day = MonthCalendar.day(
                of: calendarView.visibleDateComponents, calendar: calendarView.calendar)
            {
                parent.visibleMonth = day
            }
        }

        func dateSelection(
            _ selection: UICalendarSelectionSingleDate,
            didSelectDate dateComponents: DateComponents?
        ) {
            guard let dateComponents,
                let day = MonthCalendar.day(of: dateComponents, calendar: .autoupdatingCurrent)
            else { return }
            parent.selection = day
        }

        /// A day stays selected: tapping it again does not clear the selection.
        func dateSelection(
            _ selection: UICalendarSelectionSingleDate,
            canSelectDate dateComponents: DateComponents?
        ) -> Bool {
            dateComponents != nil
        }
    }
}

/// The marker under a day: up to three dots in the activity colors, or the rest-day
/// symbol.
///
/// It lays out its subviews itself and reports its size, because the calendar places a
/// custom decoration by its intrinsic size. The colors are dynamic system colors, so
/// they follow light and dark appearance without reloading.
private final class MarkerView: UIView {
    private static let dotSize: CGFloat = 6
    private static let spacing: CGFloat = 3

    private let parts: [UIView]

    init(marker: DayMarker) {
        if marker.activities.isEmpty {
            let image = UIImageView(
                image: UIImage(
                    systemName: "moon.zzz.fill",
                    withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption2)))
            image.tintColor = .secondaryLabel
            parts = [image]
        } else {
            parts = marker.activities.prefix(DayMarker.maximumDots).map { activity in
                let dot = UIView()
                dot.backgroundColor = activity.map { UIColor($0.color) } ?? .secondaryLabel
                dot.layer.cornerRadius = Self.dotSize / 2
                return dot
            }
        }
        super.init(frame: .zero)
        isAccessibilityElement = false
        parts.forEach(addSubview)
        frame.size = intrinsicContentSize
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize {
        if parts.count == 1, let image = parts.first as? UIImageView {
            return image.intrinsicContentSize
        }
        let count = CGFloat(parts.count)
        return CGSize(
            width: count * Self.dotSize + (count - 1) * Self.spacing, height: Self.dotSize)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if parts.count == 1, let image = parts.first as? UIImageView {
            image.frame = bounds
            return
        }
        let size = intrinsicContentSize
        var x = (bounds.width - size.width) / 2
        for dot in parts {
            dot.frame = CGRect(
                x: x, y: (bounds.height - Self.dotSize) / 2, width: Self.dotSize,
                height: Self.dotSize)
            x += Self.dotSize + Self.spacing
        }
    }
}
