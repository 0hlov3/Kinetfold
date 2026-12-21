import Foundation
import Testing

@testable import Kinetfold

struct PlanScheduleTests {
    private let templateA = Fixture.id(201)
    private let templateB = Fixture.id(202)

    private func slot(
        _ entry: Int, week: Int = 0, _ weekday: ISOWeekday, order: Int = 0,
        kind: OccurrenceKind = .workout, template: UUID? = Fixture.id(201)
    ) -> PlanPattern.Slot {
        PlanPattern.Slot(
            entryID: Fixture.id(entry), kind: kind, weekIndex: week, weekday: weekday,
            orderInDay: order, time: nil, templateID: kind == .rest ? nil : template)
    }

    private func pattern(
        from start: LocalDate, to end: LocalDate, cycle: Int = 1, weekStart: ISOWeekday = .monday,
        _ slots: [PlanPattern.Slot]
    ) -> PlanPattern {
        PlanPattern(
            startDay: start, endDay: end, cycleLengthInWeeks: cycle, weekStart: weekStart,
            slots: slots)
    }

    // MARK: Anchoring and generation

    /// A plan starting on Thursday 24 December anchors its cycle on Monday 21 December.
    /// The Monday slot of that first week is before the start, so it produces nothing.
    @Test func cycleIsAnchoredOnTheWeekContainingTheStartDay() {
        let plan = pattern(
            from: Fixture.date(2026, 12, 24), to: Fixture.date(2027, 1, 10),
            [slot(1, .monday), slot(2, .friday)])
        #expect(plan.anchor == Fixture.date(2026, 12, 21))
        #expect(
            plan.occurrences(from: plan.startDay).map(\.day) == [
                Fixture.date(2026, 12, 25), Fixture.date(2026, 12, 28),
                Fixture.date(2027, 1, 1), Fixture.date(2027, 1, 4), Fixture.date(2027, 1, 8),
            ])
    }

    @Test func anchorFollowsThePlansWeekStartNotTheLocale() {
        let thursday = Fixture.date(2026, 12, 24)
        let end = Fixture.date(2027, 1, 31)
        #expect(
            pattern(from: thursday, to: end, weekStart: .sunday, []).anchor
                == Fixture.date(2026, 12, 20))
        #expect(pattern(from: thursday, to: end, weekStart: .thursday, []).anchor == thursday)

        // With a 2-week cycle, Sunday 27 December is in week 0 when weeks start on
        // Monday, but in week 1 when they start on Sunday.
        let monday = pattern(from: thursday, to: end, cycle: 2, weekStart: .monday, [])
        let sunday = pattern(from: thursday, to: end, cycle: 2, weekStart: .sunday, [])
        #expect(monday.weekIndex(of: Fixture.date(2026, 12, 27)) == 0)
        #expect(sunday.weekIndex(of: Fixture.date(2026, 12, 27)) == 1)
    }

    @Test func multiWeekCyclesRepeat() {
        let plan = pattern(
            from: Fixture.date(2026, 12, 21), to: Fixture.date(2027, 1, 17), cycle: 2,
            [slot(1, week: 0, .monday), slot(2, week: 1, .wednesday)])
        #expect(
            plan.occurrences(from: plan.startDay).map {
                [$0.entryID, $0.day.dayKey] as [AnyHashable]
            } == [
                [Fixture.id(1), 20_261_221], [Fixture.id(2), 20_261_230],
                [Fixture.id(1), 20_270_104], [Fixture.id(2), 20_270_113],
            ])
    }

    @Test func severalWorkoutsOnOneDayKeepTheirOrder() {
        let plan = pattern(
            from: Fixture.date(2026, 12, 21), to: Fixture.date(2026, 12, 21),
            [slot(2, .monday, order: 1), slot(1, .monday, order: 0), slot(3, .monday, order: 2)])
        #expect(
            plan.occurrences(from: plan.startDay).map(\.entryID) == [
                Fixture.id(1), Fixture.id(2), Fixture.id(3),
            ])
    }

    @Test func restSlotsAreGeneratedAndSlotsWithoutTemplateAreNot() {
        let plan = pattern(
            from: Fixture.date(2026, 12, 21), to: Fixture.date(2026, 12, 27),
            [slot(1, .sunday, kind: .rest), slot(2, .monday, template: nil)])
        let occurrences = plan.occurrences(from: plan.startDay)
        #expect(occurrences.map(\.kind) == [.rest])
        #expect(occurrences.first?.day == Fixture.date(2026, 12, 27))
    }

    @Test func generationStartsAtTheGivenDay() {
        let plan = pattern(
            from: Fixture.date(2026, 12, 21), to: Fixture.date(2027, 1, 3), [slot(1, .monday)])
        #expect(
            plan.occurrences(from: Fixture.date(2026, 12, 22)).map(\.day) == [
                Fixture.date(2026, 12, 28)
            ])
        #expect(plan.occurrences(from: Fixture.date(2027, 2, 1)).isEmpty)
    }

    /// A year-long weekly plan spans both daylight saving transitions. Days are civil
    /// dates, so each week has exactly one occurrence per slot, on the right weekday.
    @Test func yearLongPlanAcrossDaylightSavingTransitions() {
        let plan = pattern(
            from: Fixture.date(2026, 1, 5), to: Fixture.date(2027, 1, 3),
            [slot(1, .sunday), slot(2, .monday)])
        let occurrences = plan.occurrences(from: plan.startDay)
        #expect(occurrences.count == 104)
        #expect(occurrences.contains { $0.day == Fixture.date(2026, 3, 29) })
        #expect(occurrences.contains { $0.day == Fixture.date(2026, 10, 25) })
        #expect(occurrences.allSatisfy { [.sunday, .monday].contains($0.day.weekday) })
    }

    @Test func planLimits() {
        let start = Fixture.date(2026, 1, 1)
        #expect(pattern(from: start, to: start.adding(days: 730)!, []).validate().isEmpty)
        #expect(
            pattern(from: start, to: start.adding(days: 731)!, []).validate().map(\.code) == [
                .valueTooLarge
            ])
        #expect(
            pattern(from: start, to: start.adding(days: -1)!, []).validate().map(\.code) == [
                .invertedRange
            ])
        #expect(
            pattern(from: start, to: start, cycle: 0, []).validate().map(\.code) == [
                .repeatCountOutOfRange
            ])
        #expect(
            pattern(from: start, to: start, cycle: 2, [slot(1, week: 2, .monday)]).validate()
                == [ValidationIssue(.repeatCountOutOfRange, at: Fixture.id(1))])
        #expect(
            pattern(from: start, to: start.adding(days: 731)!, [slot(1, .monday)]).occurrences(
                from: start
            ).isEmpty)
    }

    // MARK: Reconciliation

    private func existing(
        _ desired: DesiredOccurrence, id: Int, untouched: Bool = true, movedTo day: LocalDate? = nil
    ) -> ExistingOccurrence {
        ExistingOccurrence(
            id: Fixture.id(id), key: desired.key, day: day ?? desired.day, kind: desired.kind,
            orderInDay: desired.orderInDay, time: desired.time, templateID: desired.templateID,
            isUntouched: untouched)
    }

    private let today = Fixture.date(2026, 12, 23)

    private var weekly: PlanPattern {
        pattern(
            from: Fixture.date(2026, 12, 14), to: Fixture.date(2027, 1, 10),
            [slot(1, .monday), slot(2, .thursday)])
    }

    @Test func createsOnlyFutureOccurrences() {
        let actions = OccurrenceReconciler.actions(
            existing: [], desired: weekly.occurrences(from: weekly.startDay), today: today)
        let created = actions.compactMap { action -> LocalDate? in
            if case .create(let occurrence) = action { occurrence.day } else { nil }
        }
        #expect(created.count == actions.count)
        #expect(created.first == Fixture.date(2026, 12, 24))
        #expect(created.allSatisfy { $0 >= today })
    }

    @Test func reconciliationIsIdempotent() {
        let desired = weekly.occurrences(from: today)
        let stored = desired.enumerated().map { existing($1, id: 1000 + $0) }
        #expect(
            OccurrenceReconciler.actions(existing: stored, desired: desired, today: today).isEmpty)
    }

    @Test func neverRecreatesTouchedOrCancelledOccurrences() {
        let desired = weekly.occurrences(from: today)
        // The first occurrence was rescheduled, the second cancelled: both are touched.
        let stored =
            [
                existing(desired[0], id: 1, untouched: false, movedTo: Fixture.date(2026, 12, 26)),
                existing(desired[1], id: 2, untouched: false),
            ] + desired.dropFirst(2).enumerated().map { existing($1, id: 10 + $0) }
        #expect(
            OccurrenceReconciler.actions(existing: stored, desired: desired, today: today).isEmpty)
    }

    @Test func removingASlotRemovesOnlyUntouchedFutureOccurrences() {
        let all = weekly.occurrences(from: weekly.startDay)
        let stored = all.enumerated().map { index, occurrence in
            // Occurrence 5 was skipped by the user.
            existing(occurrence, id: 100 + index, untouched: index != 5)
        }
        var withoutThursdays = weekly
        withoutThursdays.slots.removeAll { $0.weekday == .thursday }

        let actions = OccurrenceReconciler.actions(
            existing: stored,
            desired: withoutThursdays.occurrences(from: withoutThursdays.startDay),
            today: today)
        let removed = Set(
            actions.compactMap { action -> UUID? in
                if case .remove(let id) = action { id } else { nil }
            })
        let expected = Set(
            stored.enumerated().filter { index, occurrence in
                occurrence.key.entryID == Fixture.id(2) && occurrence.day >= today && index != 5
            }.map(\.element.id))
        #expect(removed == expected)
        #expect(!removed.isEmpty)
        #expect(actions.count == removed.count)
    }

    @Test func shorteningThePeriodKeepsHistoryAndTouchedOccurrences() {
        let all = weekly.occurrences(from: weekly.startDay)
        let stored = all.enumerated().map {
            existing($1, id: 100 + $0, untouched: $0 != all.count - 1)
        }
        var shorter = weekly
        shorter.endDay = Fixture.date(2026, 12, 27)
        let actions = OccurrenceReconciler.actions(
            existing: stored, desired: shorter.occurrences(from: shorter.startDay), today: today)
        let removed = actions.compactMap { action -> UUID? in
            if case .remove(let id) = action { id } else { nil }
        }
        let removedDays = stored.filter { removed.contains($0.id) }.map(\.day)
        #expect(removedDays.allSatisfy { $0 > Fixture.date(2026, 12, 27) })
        #expect(!removed.contains(stored.last!.id), "a touched occurrence is kept")
        #expect(removed.count == 3)
    }

    @Test func changingASlotsTemplateUpdatesOnlyUntouchedFutureOccurrences() {
        let all = weekly.occurrences(from: weekly.startDay)
        let stored = all.enumerated().map { existing($1, id: 100 + $0, untouched: $0 != 4) }
        var changed = weekly
        changed.slots[0].templateID = templateB
        let actions = OccurrenceReconciler.actions(
            existing: stored, desired: changed.occurrences(from: changed.startDay), today: today)
        let updated = actions.compactMap { action -> UUID? in
            if case .update(let id, let target) = action, target.templateID == templateB {
                id
            } else {
                nil
            }
        }
        let expected = stored.enumerated().filter { index, occurrence in
            occurrence.key.entryID == Fixture.id(1) && occurrence.day >= today && index != 4
        }.map(\.element.id)
        #expect(updated == expected)
        #expect(actions.count == updated.count)
    }

    // MARK: Status

    @Test func calendarStatusPrecedence() {
        let day = Fixture.date(2026, 12, 21)
        func status(
            _ planning: PlanningStatus, _ attempts: [SessionStatus],
            kind: OccurrenceKind = .workout,
            today: LocalDate = Fixture.date(2026, 12, 21)
        ) -> CalendarStatus {
            CalendarStatus(
                kind: kind, planning: planning, day: day, today: today, attempts: attempts)
        }
        let later = Fixture.date(2026, 12, 22)
        #expect(status(.planned, []) == .planned)
        #expect(status(.planned, [], today: later) == .missed)
        #expect(status(.planned, [.cancelled], today: later) == .missed)
        #expect(status(.planned, [.cancelled, .inProgress]) == .inProgress)
        #expect(status(.planned, [.completed, .inProgress]) == .inProgress)
        #expect(status(.planned, [.cancelled, .completed], today: later) == .completed)
        #expect(status(.skipped, [.completed]) == .completed)
        #expect(status(.skipped, [], today: later) == .skipped)
        #expect(status(.cancelled, [.cancelled]) == .cancelled)
        #expect(status(.planned, [], kind: .rest, today: later) == .rest)
        #expect(status(.cancelled, [], kind: .rest) == .cancelled)
    }

    @Test func restDaysNeverHideWorkouts() {
        #expect(DayKind([]) == .free)
        #expect(DayKind([(.rest, .rest)]) == .rest)
        #expect(
            DayKind([(.rest, .rest), (.workout, .planned)]) == .training(alsoMarkedAsRest: true))
        #expect(
            DayKind([(.rest, .cancelled), (.workout, .completed)])
                == .training(alsoMarkedAsRest: false))
        #expect(DayKind([(.workout, .cancelled)]) == .free)
    }

    // MARK: Unreadable templates

    @Test func workoutsFromUnreadableTemplatesAreReportedNotCreated() {
        let plan = pattern(
            from: today, to: Fixture.date(2027, 1, 10),
            [slot(1, .monday, template: templateA), slot(2, .thursday, template: templateB)])
        let desired = plan.occurrences(from: today)
        let result = OccurrenceReconciler.plan(
            existing: [], desired: desired, today: today, unreadableTemplateIDs: [templateB])

        let created = result.actions.compactMap { action -> UUID? in
            if case .create(let occurrence) = action { occurrence.templateID } else { nil }
        }
        #expect(created.allSatisfy { $0 == templateA })
        #expect(created.count == desired.count { $0.templateID == templateA })
        #expect(result.unresolved.count == desired.count { $0.templateID == templateB })
        #expect(result.unresolved.allSatisfy { $0.reason == .unreadableTemplate(templateB) })
        // Running it again reports the same and still creates nothing from templateB.
        #expect(
            OccurrenceReconciler.plan(
                existing: [], desired: desired, today: today, unreadableTemplateIDs: [templateB])
                == result)
    }

    /// An occurrence with a valid snapshot is never switched to a template that cannot
    /// be read, and never removed because of one. Changes that keep its template, such
    /// as a new time, still apply.
    @Test func existingOccurrencesAreProtectedFromUnreadableTemplates() {
        let old = pattern(from: today, to: Fixture.date(2027, 1, 10), [slot(1, .thursday)])
        let stored = old.occurrences(from: today).enumerated().map { existing($1, id: 100 + $0) }

        // The slot switches to template B, which cannot be read.
        let switched = pattern(
            from: today, to: Fixture.date(2027, 1, 10), [slot(1, .thursday, template: templateB)])
        let blocked = OccurrenceReconciler.plan(
            existing: stored, desired: switched.occurrences(from: today), today: today,
            unreadableTemplateIDs: [templateB])
        #expect(blocked.actions.isEmpty)
        #expect(blocked.unresolved.count == stored.count)

        // The slot keeps template A, which became unreadable, and gets a time.
        var timed = old
        timed.slots[0].time = LocalTime(hour: 7, minute: 0)
        let retimed = OccurrenceReconciler.plan(
            existing: stored, desired: timed.occurrences(from: today), today: today,
            unreadableTemplateIDs: [templateA])
        #expect(retimed.unresolved.isEmpty)
        #expect(retimed.actions.count == stored.count)
        #expect(
            retimed.actions.allSatisfy { if case .update = $0 { true } else { false } })

        // Unchanged pattern, unreadable template: nothing to do, nothing removed.
        let unchanged = OccurrenceReconciler.plan(
            existing: stored, desired: old.occurrences(from: today), today: today,
            unreadableTemplateIDs: [templateA])
        #expect(unchanged == ReconciliationPlan())
    }

    // MARK: Previews

    @Test func previewCountsAndKeptOccurrences() {
        let old = weekly
        let desired = old.occurrences(from: today)
        var stored = desired.enumerated().map { existing($1, id: 100 + $0) }
        stored[0].isUntouched = false  // moved or customized by the user
        stored[1].isUntouched = false
        stored[1].isCancelled = true

        // Remove the Thursday slot.
        var changed = old
        changed.slots.removeAll { $0.entryID == Fixture.id(2) }
        let preview = PlanPreview(
            desired: changed.occurrences(from: today), existing: stored, today: today,
            unreadableTemplateIDs: [])

        let thursdays = stored.filter { $0.key.entryID == Fixture.id(2) }
        #expect(preview.summary.removed == thursdays.count { $0.isUntouched })
        #expect(preview.summary.created == 0)
        // The touched Thursday is kept; the cancelled one is not listed as scheduled.
        let keptThursday = thursdays.filter { !$0.isUntouched && !$0.isCancelled }.map(\.id)
        #expect(preview.keptChangedByUser == keptThursday)
    }

    // MARK: Day boundaries

    @Test func nextDayStartsAtTheNextLocalMidnight() {
        let evening = Fixture.instant(2026, 12, 21, 23, 59)
        #expect(
            LocalDate.startOfNextDay(after: evening, in: Fixture.berlin)
                == Fixture.instant(2026, 12, 22, 0))
        // The night clocks go forward in Berlin (29 March 2026) and back (25 October).
        for (day, next) in [(28, 29), (24, 25)] {
            let month = day == 28 ? 3 : 10
            let start = LocalDate.startOfNextDay(
                after: Fixture.instant(2026, month, day, 12), in: Fixture.berlin)
            #expect(start == Fixture.instant(2026, month, next, 0))
        }
    }

    /// In Santiago, clocks jump from 00:00 to 01:00 on 6 September 2026: that day has no
    /// midnight, and the day starts at the first instant that exists.
    @Test func nextDayStartsEvenWithoutAMidnight() throws {
        let santiago = try #require(TimeZone(identifier: "America/Santiago"))
        let evening = Fixture.instant(2026, 9, 5, 22, in: santiago)
        let start = LocalDate.startOfNextDay(after: evening, in: santiago)
        #expect(LocalDate(start, in: santiago) == Fixture.date(2026, 9, 6))
        #expect(LocalDate(start.addingTimeInterval(-1), in: santiago) == Fixture.date(2026, 9, 5))
    }

    @Test func nextDayAcrossMonthAndYearBoundaries() {
        for (instant, expected) in [
            (Fixture.instant(2026, 12, 31, 18), Fixture.instant(2027, 1, 1, 0)),
            (Fixture.instant(2028, 2, 28, 18), Fixture.instant(2028, 2, 29, 0)),
            (Fixture.instant(2027, 2, 28, 18), Fixture.instant(2027, 3, 1, 0)),
        ] {
            #expect(LocalDate.startOfNextDay(after: instant, in: Fixture.berlin) == expected)
        }
    }
}
