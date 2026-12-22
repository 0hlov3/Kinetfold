import Foundation
import Testing

@testable import Kinetfold

/// Plan drafts, plan phases, and the order of a day, without a store.
struct PlanDraftTests {
    private let today = Fixture.date(2026, 12, 21)  // a Monday
    private let run = Fixture.id(1)
    private let lift = Fixture.id(2)
    private let broken = Fixture.id(3)

    private func time(_ hour: Int, _ minute: Int = 0) -> LocalTime {
        LocalTime(hour: hour, minute: minute)!
    }

    private func draft(_ slots: [PlanDraft.Slot]) -> PlanDraft {
        PlanDraft(
            name: "Base", startDay: today, endDay: Fixture.date(2027, 3, 14), weekStart: .monday,
            slots: slots)
    }

    // MARK: New plans

    @Test func newPlanStartsAtTheNextWeekStart() {
        // Monday weeks: today is a Monday, so the plan starts today.
        let monday = PlanDraft.newPlan(today: today, weekStart: .monday)
        #expect(monday.startDay == today)
        #expect(monday.endDay == Fixture.date(2027, 3, 14))
        #expect(monday.cycleLengthInWeeks == 1)
        #expect(monday.slots.isEmpty)

        // Sunday weeks start on the next Sunday; twelve weeks later is a Saturday.
        let sunday = PlanDraft.newPlan(today: today, weekStart: .sunday)
        #expect(sunday.startDay == Fixture.date(2026, 12, 27))
        #expect(sunday.endDay == Fixture.date(2027, 3, 20))
        #expect(sunday.endDay.weekday == .saturday)
        #expect(sunday.pattern.validate().isEmpty)
    }

    // MARK: Order

    @Test func slotOrderIsThePositionWithinTheDayNotTheTime() {
        let evening = PlanDraft.Slot.workout(lift, on: .monday, at: time(18), id: Fixture.id(10))
        let morning = PlanDraft.Slot.workout(run, on: .monday, at: time(7), id: Fixture.id(11))
        let tuesday = PlanDraft.Slot.rest(on: .tuesday, id: Fixture.id(12))
        let pattern = draft([evening, tuesday, morning]).pattern

        let orders = Dictionary(
            uniqueKeysWithValues: pattern.slots.map { ($0.entryID, $0.orderInDay) })
        // The evening workout was put first by the user, so it stays first.
        #expect(orders[evening.id] == 0)
        #expect(orders[morning.id] == 1)
        #expect(orders[tuesday.id] == 0)
    }

    /// Shortening the cycle drops the weeks that no longer exist, from the draft only;
    /// lengthening it adds empty weeks. The length stays within 1 to 52 weeks.
    @Test func changingTheCycleLength() {
        var plan = draft([
            .workout(run, weekIndex: 0, on: .monday), .workout(lift, weekIndex: 1, on: .monday),
            .workout(run, weekIndex: 2, on: .friday),
        ])
        plan.setCycleLength(3)
        #expect(plan.slots.count == 3)
        plan.setCycleLength(2)
        #expect(plan.cycleLengthInWeeks == 2)
        #expect(plan.slots.map(\.weekIndex) == [0, 1])
        plan.setCycleLength(0)
        #expect(plan.cycleLengthInWeeks == 1)
        #expect(plan.slots.map(\.templateID) == [run])
        plan.setCycleLength(99)
        #expect(plan.cycleLengthInWeeks == 52)
        #expect(plan.pattern.validate().isEmpty)
    }

    @Test func weeksStartOnTheirFirstDay() {
        #expect(ISOWeekday.monday.week.first == .monday)
        #expect(
            ISOWeekday.sunday.week == [
                .sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday,
            ])
        #expect(ISOWeekday.monday.name(in: Locale(identifier: "de_DE")) == "Montag")
        #expect(ISOWeekday.sunday.name(in: Locale(identifier: "en_US")) == "Sunday")
    }

    @Test func movingASlotOnlyReordersItsDay() {
        let a = PlanDraft.Slot.workout(run, on: .monday, id: Fixture.id(10))
        let b = PlanDraft.Slot.workout(lift, on: .monday, id: Fixture.id(11))
        let c = PlanDraft.Slot.rest(on: .wednesday, id: Fixture.id(12))
        let d = PlanDraft.Slot.workout(run, on: .monday, id: Fixture.id(13))
        var plan = draft([a, b, c, d])

        plan.moveSlot(id: d.id, toPositionInDay: 0)
        #expect(plan.slots(weekIndex: 0, weekday: .monday).map(\.id) == [d.id, a.id, b.id])
        plan.moveSlot(id: d.id, toPositionInDay: 99)
        #expect(plan.slots(weekIndex: 0, weekday: .monday).map(\.id) == [a.id, b.id, d.id])
        plan.moveSlot(id: a.id, toPositionInDay: 1)
        #expect(plan.slots(weekIndex: 0, weekday: .monday).map(\.id) == [b.id, a.id, d.id])
        #expect(plan.slots(weekIndex: 0, weekday: .wednesday).map(\.id) == [c.id])

        // A slot alone on its day stays where it is.
        plan.moveSlot(id: c.id, toPositionInDay: 3)
        #expect(plan.slots.count == 4)
    }

    @Test func sortingByTimeIsExplicitAndKeepsUntimedSlotsInOrder() {
        let untimed1 = PlanDraft.Slot.workout(run, on: .monday, id: Fixture.id(10))
        let evening = PlanDraft.Slot.workout(lift, on: .monday, at: time(18), id: Fixture.id(11))
        let untimed2 = PlanDraft.Slot.rest(on: .monday, id: Fixture.id(12))
        let morning = PlanDraft.Slot.workout(run, on: .monday, at: time(7), id: Fixture.id(13))
        let otherDay = PlanDraft.Slot.workout(run, on: .friday, at: time(5), id: Fixture.id(14))
        var plan = draft([untimed1, evening, otherDay, untimed2, morning])

        plan.sortByTime(weekIndex: 0, weekday: .monday)

        #expect(
            plan.slots(weekIndex: 0, weekday: .monday).map(\.id)
                == [morning.id, evening.id, untimed1.id, untimed2.id])
        #expect(plan.slots[2] == otherDay)
    }

    @Test func dayOrderUsesOrderThenCreationThenID() {
        let early = Date(timeIntervalSinceReferenceDate: 0)
        let late = Date(timeIntervalSinceReferenceDate: 60)
        let keys = [
            DayOrderKey(orderInDay: 1, createdAt: early, id: Fixture.id(1)),
            DayOrderKey(orderInDay: 0, createdAt: late, id: Fixture.id(2)),
            DayOrderKey(orderInDay: 0, createdAt: early, id: Fixture.id(4)),
            DayOrderKey(orderInDay: 0, createdAt: early, id: Fixture.id(3)),
        ]
        #expect(
            keys.sorted().map(\.id) == [Fixture.id(3), Fixture.id(4), Fixture.id(2), Fixture.id(1)])
    }

    // MARK: Validation

    @Test func validDraftHasNoIssues() {
        let plan = draft([.workout(run, on: .monday), .rest(on: .sunday)])
        #expect(plan.validate(templates: [run: .readable]).isEmpty)
    }

    @Test func draftIssues() {
        var plan = draft([])
        plan.name = "  "
        plan.endDay = Fixture.date(2026, 12, 1)
        let missing = PlanDraft.Slot(
            id: Fixture.id(10), kind: .workout, weekIndex: 0, weekday: .monday, time: nil,
            templateID: nil)
        let deleted = PlanDraft.Slot.workout(Fixture.id(99), on: .monday, id: Fixture.id(11))
        plan.slots = [missing, deleted]

        let issues = plan.validate(templates: [run: .readable])
        #expect(issues.contains(.emptyName))
        #expect(issues.contains(.invalidPattern([ValidationIssue(.invertedRange)])))
        #expect(issues.contains(.missingTemplate(slot: missing.id)))
        #expect(issues.contains(.templateNotFound(slot: deleted.id)))
    }

    @Test func slotsBeyondTheCycleAreInvalid() {
        var plan = draft([.workout(run, weekIndex: 1, on: .monday, id: Fixture.id(10))])
        #expect(!plan.validate(templates: [run: .readable]).isEmpty)
        plan.cycleLengthInWeeks = 2
        #expect(plan.validate(templates: [run: .readable]).isEmpty)
    }

    /// An unreadable template cannot be chosen, but a slot that already uses one keeps
    /// it, so the rest of the plan can still be edited.
    @Test func unreadableTemplatesCanBeKeptButNotChosen() {
        let slot = PlanDraft.Slot.workout(broken, on: .monday, id: Fixture.id(10))
        let plan = draft([slot])
        let templates: [UUID: PlanDraft.TemplateState] = [broken: .unreadable, run: .readable]

        #expect(plan.validate(templates: templates) == [.unreadableTemplate(slot: slot.id)])
        #expect(
            plan.validate(templates: templates, storedTemplateIDs: [slot.id: run])
                == [.unreadableTemplate(slot: slot.id)])
        #expect(plan.validate(templates: templates, storedTemplateIDs: [slot.id: broken]).isEmpty)
    }

    @Test func restSlotsCarryNoTemplate() {
        var rest = PlanDraft.Slot.rest(on: .monday)
        rest.templateID = run
        #expect(draft([rest]).pattern.slots.first?.templateID == nil)
    }

    // MARK: Phases

    @Test func planPhases() {
        let start = Fixture.date(2026, 12, 28)
        let end = Fixture.date(2027, 1, 31)
        #expect(PlanPhase(startDay: start, endDay: end, today: today) == .upcoming)
        #expect(PlanPhase(startDay: start, endDay: end, today: start) == .current)
        #expect(PlanPhase(startDay: start, endDay: end, today: end) == .current)
        #expect(
            PlanPhase(startDay: start, endDay: end, today: Fixture.date(2027, 2, 1)) == .ended)
        #expect(PlanPhase.upcoming.allowsArchiving)
        #expect(!PlanPhase.current.allowsArchiving)
        #expect(PlanPhase.ended.allowsArchiving)
    }

    @Test func lastDaysForEndingKeepThePeriodValid() {
        let end = Fixture.date(2027, 1, 31)
        // Started earlier: from yesterday to the current end.
        #expect(
            PlanPhase.lastDaysForEnding(
                startDay: Fixture.date(2026, 12, 1), endDay: end, today: today)
                == Fixture.date(2026, 12, 20)...end)
        // Starts today: never before the start day.
        #expect(
            PlanPhase.lastDaysForEnding(startDay: today, endDay: end, today: today)
                == today...end)
        // Not started, or already ended: cannot be ended.
        #expect(
            PlanPhase.lastDaysForEnding(
                startDay: Fixture.date(2026, 12, 22), endDay: end, today: today) == nil)
        #expect(
            PlanPhase.lastDaysForEnding(
                startDay: Fixture.date(2026, 11, 1), endDay: Fixture.date(2026, 12, 20),
                today: today) == nil)
    }
}
