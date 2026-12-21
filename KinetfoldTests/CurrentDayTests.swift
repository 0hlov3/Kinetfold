import Foundation
import SwiftData
import Testing

@testable import Kinetfold

/// The app's current day, driven by a clock and time zone the test controls.
@MainActor
struct CurrentDayTests {
    /// A clock and a time zone that tests move by hand.
    @MainActor
    private final class TestEnvironment {
        var now: Date
        var timeZone: TimeZone

        init(now: Date, timeZone: TimeZone = Fixture.berlin) {
            self.now = now
            self.timeZone = timeZone
        }

        func makeCurrentDay() -> CurrentDay {
            CurrentDay(clock: { self.now }, timeZone: { self.timeZone })
        }
    }

    @Test func refreshFollowsAGenuineDayTransition() {
        let environment = TestEnvironment(now: Fixture.instant(2026, 12, 21, 23, 59))
        let currentDay = environment.makeCurrentDay()
        #expect(currentDay.today == Fixture.date(2026, 12, 21))
        #expect(currentDay.intervalUntilNextDay == 60)

        environment.now.addTimeInterval(59)
        #expect(!currentDay.refresh())
        #expect(currentDay.today == Fixture.date(2026, 12, 21))

        environment.now.addTimeInterval(2)
        #expect(currentDay.refresh())
        #expect(currentDay.today == Fixture.date(2026, 12, 22))
        #expect(currentDay.intervalUntilNextDay == 86_400 - 1)
    }

    @Test func dayTransitionsAcrossMonthYearAndDaylightSaving() {
        let environment = TestEnvironment(now: Fixture.instant(2026, 12, 31, 23, 30))
        let currentDay = environment.makeCurrentDay()
        environment.now = Fixture.instant(2027, 1, 1, 0, 1)
        #expect(currentDay.refresh())
        #expect(currentDay.today == Fixture.date(2027, 1, 1))

        // The night clocks go back in Berlin, 25 October 2026, has 25 hours.
        environment.now = Fixture.instant(2026, 10, 25, 0, 30)
        currentDay.refresh()
        #expect(currentDay.intervalUntilNextDay == 24.5 * 3600)
        environment.now = Fixture.instant(2026, 10, 25, 23, 59)
        #expect(!currentDay.refresh())
        environment.now = Fixture.instant(2026, 10, 26, 0, 0)
        #expect(currentDay.refresh())
        #expect(currentDay.today == Fixture.date(2026, 10, 26))
    }

    /// The sleeping loop that runs while the app is in the foreground ends a moment
    /// after midnight and moves to the next day, without any notification.
    @Test func followingDayChangesMovesToTheNextDay() async throws {
        // A real clock, started a second before midnight in Berlin.
        let offset = Fixture.instant(2026, 12, 21, 23, 59).addingTimeInterval(59)
            .timeIntervalSinceNow
        let currentDay = CurrentDay(
            clock: { Date.now.addingTimeInterval(offset) }, timeZone: { Fixture.berlin })
        #expect(currentDay.today == Fixture.date(2026, 12, 21))

        let task = Task { await currentDay.followDayChanges() }
        defer { task.cancel() }
        // The change is due after about 1.5 seconds. The deadline is generous because
        // tests run in parallel and can delay the loop; it returns as soon as the day
        // changes.
        let deadline = ContinuousClock.now + .seconds(30)
        while currentDay.today == Fixture.date(2026, 12, 21), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(currentDay.today == Fixture.date(2026, 12, 22))
    }

    /// Travelling changes what today is, but never the day or time a workout is
    /// planned for: planned days and times are floating, not instants.
    @Test func timeZoneChangesMoveTodayButNotScheduledDays() throws {
        let store = try TestStore()
        let context = store.context
        let template = try WorkoutTemplate.create(
            Fixture.intervals, now: TestClock.now, in: context)
        let tuesday = Fixture.date(2026, 12, 22)
        let seven = try #require(LocalTime(hour: 7, minute: 0))
        let occurrence = try ScheduledWorkout.schedule(
            template, on: tuesday, at: seven, now: TestClock.now, in: context)

        // 23:30 on Monday in Berlin is already 11:30 on Tuesday in Auckland.
        let environment = TestEnvironment(now: Fixture.instant(2026, 12, 21, 23, 30))
        let currentDay = environment.makeCurrentDay()
        #expect(currentDay.today == Fixture.date(2026, 12, 21))
        #expect(occurrence.calendarStatus(today: currentDay.today) == .planned)

        environment.timeZone = Fixture.auckland
        #expect(currentDay.refresh())
        #expect(currentDay.today == tuesday)
        #expect(occurrence.day == tuesday)
        #expect(occurrence.time == seven)
        #expect(occurrence.calendarStatus(today: currentDay.today) == .planned)

        environment.timeZone = Fixture.losAngeles
        #expect(currentDay.refresh())
        #expect(currentDay.today == Fixture.date(2026, 12, 21))
        #expect(occurrence.day == tuesday)
        // 07:00 stays 07:00 local time wherever the device is.
        let resolved = seven.resolved(on: tuesday, in: Fixture.losAngeles)
        #expect(resolved == Fixture.instant(2026, 12, 22, 7, in: Fixture.losAngeles))
    }

    /// Once the day changes, a workout that was not done becomes missed, for every view
    /// that reads the same current day.
    @Test func missedStatusFollowsTheCurrentDay() throws {
        let store = try TestStore()
        let context = store.context
        let template = try WorkoutTemplate.create(
            Fixture.intervals, now: TestClock.now, in: context)
        let occurrence = try ScheduledWorkout.schedule(
            template, on: Fixture.date(2026, 12, 21), now: TestClock.now, in: context)

        let environment = TestEnvironment(now: Fixture.instant(2026, 12, 21, 20))
        let currentDay = environment.makeCurrentDay()
        #expect(occurrence.calendarStatus(today: currentDay.today) == .planned)
        environment.now = Fixture.instant(2026, 12, 22, 0, 0)
        currentDay.refresh()
        #expect(occurrence.calendarStatus(today: currentDay.today) == .missed)
    }

    #if DEBUG
        @Test func simulatedClockStartsAtTheGivenInstant() throws {
            let clock = try #require(
                CurrentDay.simulatedClock(arguments: [
                    "-KinetfoldSimulatedNow", "2026-12-21T23:59:50+01:00",
                ]))
            let expected = Fixture.instant(2026, 12, 21, 23, 59).addingTimeInterval(50)
            #expect(abs(clock().timeIntervalSince(expected)) < 5)
            #expect(
                CurrentDay.simulatedClock(arguments: ["-KinetfoldSimulatedNow", "soon"]) == nil)
            #expect(CurrentDay.simulatedClock(arguments: []) == nil)
        }
    #endif
}
