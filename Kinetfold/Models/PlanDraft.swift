import Foundation

/// A training plan as the user edits it: plain values, saved in one transaction by
/// `TrainingPlan.save`.
///
/// Like `WorkoutDraft`, a draft is a copy. Editing it changes nothing in the store, so
/// cancelling an edit is just dropping the value.
///
/// **Order.** The order of `slots` is the order of the workouts within a day: the first
/// slot on Monday of week 1 comes first on those Mondays. Saving never reorders slots,
/// not even by time; `sortByTime` does that when the user asks for it.
///
/// **Identity.** A slot's `id` is the `PlanEntry.id` it was loaded from, or a new UUID.
/// Saving updates entries in place by ID, so the occurrences a slot generated keep their
/// identity (`OccurrenceKey`) when its time, template, or position changes.
nonisolated struct PlanDraft: Hashable, Sendable {
    struct Slot: Hashable, Sendable, Identifiable {
        var id: UUID
        var kind: OccurrenceKind
        var weekIndex: Int
        var weekday: ISOWeekday
        var time: LocalTime?
        /// The workout. Always `nil` for a rest day.
        var templateID: UUID?

        static func workout(
            _ templateID: UUID, weekIndex: Int = 0, on weekday: ISOWeekday,
            at time: LocalTime? = nil, id: UUID = UUID()
        ) -> Slot {
            Slot(
                id: id, kind: .workout, weekIndex: weekIndex, weekday: weekday, time: time,
                templateID: templateID)
        }

        static func rest(weekIndex: Int = 0, on weekday: ISOWeekday, id: UUID = UUID()) -> Slot {
            Slot(
                id: id, kind: .rest, weekIndex: weekIndex, weekday: weekday, time: nil,
                templateID: nil)
        }

        func isOnSameDay(as other: Slot) -> Bool {
            weekIndex == other.weekIndex && weekday == other.weekday
        }
    }

    /// Why a draft cannot be saved.
    enum Issue: Hashable, Sendable {
        case emptyName
        /// The period or the cycle is not valid (`PlanPattern.validate`).
        case invalidPattern([ValidationIssue])
        /// A workout slot without a workout.
        case missingTemplate(slot: UUID)
        /// The slot's workout no longer exists.
        case templateNotFound(slot: UUID)
        /// A workout that cannot be read was chosen for a slot. A slot that already used
        /// it may keep it, so a plan stays editable; a new choice may not.
        case unreadableTemplate(slot: UUID)
    }

    /// Whether a template's content can be read.
    enum TemplateState: Hashable, Sendable {
        case readable
        case unreadable
    }

    var name: String
    var notes: String
    var startDay: LocalDate
    var endDay: LocalDate
    var cycleLengthInWeeks: Int
    var weekStart: ISOWeekday
    var slots: [Slot]

    init(
        name: String, notes: String = "", startDay: LocalDate, endDay: LocalDate,
        cycleLengthInWeeks: Int = 1, weekStart: ISOWeekday, slots: [Slot] = []
    ) {
        self.name = name
        self.notes = notes
        self.startDay = startDay
        self.endDay = endDay
        self.cycleLengthInWeeks = cycleLengthInWeeks
        self.weekStart = weekStart
        self.slots = slots
    }

    /// A new weekly plan that starts at the beginning of the next training week (today,
    /// if a week starts today) and runs for `weeks` weeks.
    static func newPlan(
        name: String = "", today: LocalDate, weekStart: ISOWeekday, weeks: Int = 12
    ) -> PlanDraft {
        let offset = (weekStart.rawValue - today.weekday.rawValue + 7) % 7
        let start = today.adding(days: offset) ?? today
        let end = start.adding(days: max(1, weeks) * 7 - 1) ?? start
        return PlanDraft(name: name, startDay: start, endDay: end, weekStart: weekStart)
    }

    // MARK: Slots

    /// Changes how many weeks the cycle repeats. Shortening it removes the slots of the
    /// weeks that no longer exist, from the draft only; nothing is stored until saved.
    mutating func setCycleLength(_ weeks: Int) {
        let length = min(
            max(weeks, PlanPattern.cycleLengthInWeeks.lowerBound),
            PlanPattern.cycleLengthInWeeks.upperBound)
        cycleLengthInWeeks = length
        slots.removeAll { $0.weekIndex >= length }
    }

    /// The slots of one day of the cycle, in order.
    func slots(weekIndex: Int, weekday: ISOWeekday) -> [Slot] {
        slots.filter { $0.weekIndex == weekIndex && $0.weekday == weekday }
    }

    /// Adds a slot after the slots already on its day.
    mutating func append(_ slot: Slot) {
        slots.append(slot)
    }

    mutating func removeSlot(id: UUID) {
        slots.removeAll { $0.id == id }
    }

    /// Moves a slot to `position` among the slots of its day (0 is first).
    mutating func moveSlot(id: UUID, toPositionInDay position: Int) {
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
        let slot = slots.remove(at: index)
        let sameDay = slots.indices.filter { slots[$0].isOnSameDay(as: slot) }
        let target = min(max(0, position), sameDay.count)
        let insertionIndex =
            if target < sameDay.count { sameDay[target] } else {
                sameDay.last.map { $0 + 1 } ?? index
            }
        slots.insert(slot, at: insertionIndex)
    }

    /// Orders one day's slots by time, an explicit request from the user: slots with a
    /// time first, earliest first, then the slots without one in their current order.
    mutating func sortByTime(weekIndex: Int, weekday: ISOWeekday) {
        let indices = slots.indices.filter {
            slots[$0].weekIndex == weekIndex && slots[$0].weekday == weekday
        }
        let sorted = indices.map { slots[$0] }.enumerated().sorted { lhs, rhs in
            switch (lhs.element.time, rhs.element.time) {
            case (let left?, let right?) where left != right: left < right
            case (.some, nil): true
            case (nil, .some): false
            default: lhs.offset < rhs.offset  // keep the current order otherwise
            }
        }.map(\.element)
        for (index, slot) in zip(indices, sorted) { slots[index] = slot }
    }

    // MARK: Pattern and validation

    /// The draft as a pattern. A slot's `orderInDay` is its position among the slots of
    /// its day.
    var pattern: PlanPattern {
        var positions: [Int: Int] = [:]
        let patternSlots = slots.map { slot in
            let day = slot.weekIndex * 7 + slot.weekday.rawValue
            let order = positions[day, default: 0]
            positions[day] = order + 1
            return PlanPattern.Slot(
                entryID: slot.id, kind: slot.kind, weekIndex: slot.weekIndex,
                weekday: slot.weekday, orderInDay: order, time: slot.time,
                templateID: slot.kind == .workout ? slot.templateID : nil)
        }
        return PlanPattern(
            startDay: startDay, endDay: endDay, cycleLengthInWeeks: cycleLengthInWeeks,
            weekStart: weekStart, slots: patternSlots)
    }

    /// The problems that prevent saving.
    ///
    /// - Parameters:
    ///   - templates: the state of every template the store has, by ID. A template that
    ///     is not listed does not exist.
    ///   - storedTemplateIDs: for slots that already exist as plan entries, the template
    ///     each entry uses now. A slot may keep an unreadable template it already has.
    func validate(
        templates: [UUID: TemplateState], storedTemplateIDs: [UUID: UUID] = [:]
    ) -> [Issue] {
        var issues: [Issue] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.emptyName)
        }
        let patternIssues = pattern.validate()
        if !patternIssues.isEmpty { issues.append(.invalidPattern(patternIssues)) }
        for slot in slots where slot.kind == .workout {
            guard let templateID = slot.templateID else {
                issues.append(.missingTemplate(slot: slot.id))
                continue
            }
            switch templates[templateID] {
            case nil:
                issues.append(.templateNotFound(slot: slot.id))
            case .unreadable where storedTemplateIDs[slot.id] != templateID:
                issues.append(.unreadableTemplate(slot: slot.id))
            case .readable, .unreadable:
                break
            }
        }
        return issues
    }
}
