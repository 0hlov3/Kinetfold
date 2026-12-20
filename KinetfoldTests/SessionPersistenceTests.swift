import Foundation
import SwiftData
import Testing

@testable import Kinetfold

/// Starting, resuming, and recording sessions, and keeping history intact.
@MainActor
struct SessionPersistenceTests {
    private let store: TestStore
    private var context: ModelContext { store.context }
    private let now = TestClock.now
    private let today = TestClock.today

    private let bench = Fixture.id(11)
    private let pullUp = Fixture.id(12)
    private let press = Fixture.id(13)

    init() throws { store = try TestStore() }

    private func scheduledStrength(
        on day: LocalDate? = nil
    ) throws -> (ScheduledWorkout, WorkoutTemplate) {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let occurrence = try ScheduledWorkout.schedule(
            template, on: day ?? today, now: now, in: context)
        return (occurrence, template)
    }

    // MARK: Starting and resuming

    @Test func startingFreezesTheScheduledSnapshot() throws {
        let (occurrence, _) = try scheduledStrength()
        let start = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context)
        guard case .started(let session) = start else {
            Issue.record("Expected a new session")
            return
        }
        #expect(session.status == .inProgress)
        #expect(try session.snapshot() == Fixture.strength)
        #expect(session.title == "Upper Body")
        #expect(session.activity == .strength)
        #expect(session.day == today)
        #expect(session.timeZoneIdentifier == "Europe/Berlin")
        #expect(session.scheduledWorkout === occurrence)
        let log = try session.log()
        #expect(log.exercises.map(\.plannedExerciseID) == [bench, pullUp, press])
        #expect(log.exercises.map(\.sets.count) == [3, 3, 2])
        #expect(log.exercises.allSatisfy { $0.state == .pending && !$0.hasLoggedSets })
        #expect(occurrence.calendarStatus(today: today) == .inProgress)
    }

    /// The session copies the occurrence's snapshot, including a customization, not the
    /// template's current content.
    @Test func sessionCopiesTheOccurrenceNotTheTemplate() throws {
        let (occurrence, template) = try scheduledStrength()
        var custom = Fixture.strength
        custom.title = "Short Upper Body"
        try occurrence.customize(custom, now: now, in: context)
        var edited = Fixture.strength
        edited.title = "New Upper Body"
        try template.update(to: edited, now: now, in: context)

        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        #expect(try session.snapshot().title == "Short Upper Body")
    }

    @Test func startingAgainResumesTheRunningSession() throws {
        let (occurrence, _) = try scheduledStrength()
        let first = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context)
        let second = try WorkoutSession.start(
            occurrence, at: now + 600, in: Fixture.berlin, context: context)
        guard case .resumed(let resumed) = second else {
            Issue.record("Expected the running session to be resumed")
            return
        }
        #expect(resumed === first.session)
        #expect(try store.fetchAll(WorkoutSession.self).count == 1)
    }

    @Test func onlyOneSessionCanBeInProgress() throws {
        let (first, template) = try scheduledStrength()
        let second = try ScheduledWorkout.schedule(template, on: today, now: now, in: context)
        let running = try WorkoutSession.start(first, at: now, in: Fixture.berlin, context: context)

        #expect(throws: SessionError.anotherSessionInProgress(running.session.id)) {
            try WorkoutSession.start(second, at: now, in: Fixture.berlin, context: context)
        }
        #expect(throws: SessionError.anotherSessionInProgress(running.session.id)) {
            try WorkoutSession.startAdHoc(template, at: now, in: Fixture.berlin, context: context)
        }
        #expect(try store.fetchAll(WorkoutSession.self).count == 1)
    }

    @Test func skippedOrCancelledWorkoutsCannotBeStarted() throws {
        let (occurrence, _) = try scheduledStrength()
        try occurrence.skip(now: now, in: context)
        #expect(throws: SessionError.notStartable(.skipped)) {
            try WorkoutSession.start(occurrence, at: now, in: Fixture.berlin, context: context)
        }
        try occurrence.unskip(now: now, in: context)
        try occurrence.cancel(now: now, in: context)
        #expect(throws: SessionError.notStartable(.cancelled)) {
            try WorkoutSession.start(occurrence, at: now, in: Fixture.berlin, context: context)
        }
    }

    @Test func adHocSessionHasNoScheduledWorkout() throws {
        let template = try WorkoutTemplate.create(Fixture.bodyPump, now: now, in: context)
        let session = try WorkoutSession.startAdHoc(
            template, at: now, in: Fixture.auckland, context: context)
        #expect(session.scheduledWorkout == nil)
        #expect(session.template === template)
        #expect(session.sourceTemplateID == template.id)
        #expect(try session.snapshot() == Fixture.bodyPump)
        // 08:00 in Berlin is 20:00 in Auckland, the same day.
        #expect(session.day == today)
        #expect(session.timeZoneIdentifier == "Pacific/Auckland")
    }

    @Test func sessionDayIsTheLocalDayWhereItStarted() throws {
        let template = try WorkoutTemplate.create(Fixture.bodyPump, now: now, in: context)
        let lateEvening = Fixture.instant(2026, 12, 21, 23, 30, in: Fixture.berlin)
        let session = try WorkoutSession.startAdHoc(
            template, at: lateEvening, in: Fixture.auckland, context: context)
        #expect(session.day == Fixture.date(2026, 12, 22))
    }

    /// Each attempt is its own session; the calendar status is derived from all of them.
    @Test func multipleAttemptsOfOneScheduledWorkout() throws {
        let (occurrence, _) = try scheduledStrength()
        let abandoned = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        try abandoned.abandon(at: now + 300, in: context)
        #expect(occurrence.calendarStatus(today: today) == .planned)

        let second = try WorkoutSession.start(
            occurrence, at: now + 3600, in: Fixture.berlin, context: context)
        guard case .started(let completed) = second else {
            Issue.record("Expected a second attempt")
            return
        }
        try completed.finish(at: now + 7200, in: context)

        #expect(occurrence.sessions?.count == 2)
        #expect(Set(occurrence.sessionStatuses) == [.cancelled, .completed])
        #expect(occurrence.calendarStatus(today: today) == .completed)
        #expect(abandoned.status == .cancelled)
        #expect(abandoned.endedAt == now + 300)
    }

    // MARK: Recording

    @Test func strengthExercisesOutOfOrderWithDeferral() throws {
        let (occurrence, _) = try scheduledStrength()
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session

        // The bench is busy: defer it, do the press first, then come back.
        try session.updateLog(now: now, in: context) { try $0.deferExercise(bench, at: now) }
        try session.updateLog(now: now + 60, in: context) { log in
            for set in log.exercise(press)!.sets {
                try log.logSet(
                    set.id, of: press, repetitions: 10, weightKilograms: 30, at: now + 60)
            }
            try log.completeExercise(press)
        }
        try session.updateLog(now: now + 600, in: context) { log in
            let set = log.exercise(bench)!.sets[0].id
            try log.logSet(set, of: bench, repetitions: 6, weightKilograms: 57.5, at: now + 600)
        }
        try session.updateLog(now: now + 700, in: context) { try $0.skipExercise(pullUp) }

        let log = try session.log()
        #expect(log.exercise(press)?.state == .completed)
        #expect(log.exercise(bench)?.state == .pending)
        #expect(log.exercise(bench)?.sets[0].actualRepetitions == 6)
        #expect(log.exercise(bench)?.sets[0].plannedRepetitions == 8)
        #expect(log.exercise(pullUp)?.state == .skipped)
        #expect(session.updatedAt == now + 700)
    }

    /// A workout can be finished with exercises not done; they keep their state.
    @Test func finishingEarlyKeepsUnfinishedExercises() throws {
        let (occurrence, _) = try scheduledStrength()
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        try session.updateLog(now: now, in: context) { log in
            try log.completeExercise(bench)
            try log.deferExercise(pullUp, at: now)
        }
        try session.finish(at: now + 1800, in: context)

        #expect(session.status == .completed)
        #expect(try session.log().exercises.map(\.state) == [.completed, .deferred, .pending])
        #expect(throws: SessionError.notInProgress(.completed)) {
            try session.updateLog(now: now, in: context) { try $0.completeExercise(press) }
        }
        #expect(throws: SessionError.notInProgress(.completed)) {
            try session.abandon(at: now, in: context)
        }
    }

    @Test func abandonedSessionIsFinal() throws {
        let (occurrence, _) = try scheduledStrength()
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        try session.abandon(at: now + 60, in: context)
        #expect(throws: SessionError.notInProgress(.cancelled)) {
            try session.finish(at: now, in: context)
        }
        #expect(throws: SessionError.notInProgress(.cancelled)) {
            try session.updateLog(now: now, in: context) { try $0.completeExercise(bench) }
        }
        #expect(try WorkoutSession.inProgress(in: context) == nil)
    }

    /// Nothing that happens during or after a session changes its snapshot.
    @Test func sessionSnapshotIsImmutable() throws {
        let (occurrence, template) = try scheduledStrength()
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        let frozen = try #require(session.snapshotData)

        try session.updateLog(now: now, in: context) { log in
            try log.completeExercise(press)
            try log.addSet(to: bench)
        }
        var edited = Fixture.strength
        edited.title = "Edited"
        try template.updateAndApplyToFutureOccurrences(edited, today: today, now: now, in: context)
        try session.finish(at: now + 60, in: context)

        #expect(session.snapshotData == frozen)
        #expect(try session.snapshot() == Fixture.strength)
    }

    @Test func failedLogChangeLeavesTheStoredLogUnchanged() throws {
        let (occurrence, _) = try scheduledStrength()
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        let before = session.logData

        #expect(throws: SessionLogError.invalidTransition(from: .pending, action: .resume)) {
            try session.updateLog(now: now, in: context) { log in
                try log.completeExercise(bench)
                try log.resumeExercise(pullUp)
            }
        }
        #expect(session.logData == before)
        #expect(!context.hasChanges)
    }

    @Test func unreadableLogIsNeverOverwritten() throws {
        let (occurrence, _) = try scheduledStrength()
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        let futureFormat = Data(#"{"formatVersion":2,"payload":{}}"#.utf8)
        try context.commit { session.logData = futureFormat }

        #expect(throws: PayloadError.unsupportedFormatVersion(2)) {
            try session.updateLog(now: now, in: context) { try $0.completeExercise(bench) }
        }
        #expect(session.logData == futureFormat)
    }

    @Test func enduranceSessionRecordsSummary() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let session = try WorkoutSession.startAdHoc(
            template, at: now, in: Fixture.berlin, context: context)
        try session.updateLog(now: now + 2400, in: context) {
            try $0.recordSummary(elapsedSeconds: 2400, distanceMeters: 8200)
        }
        try session.finish(at: now + 2400, in: context)
        #expect(try session.log().distanceMeters == 8200)
        #expect(try session.log().exercises.isEmpty)
    }

    /// The app is terminated during a workout: the session and every logged set are
    /// there after reopening the store, and starting the workout again resumes it.
    @Test func partiallyCompletedSessionSurvivesARestart() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            let sessionID: UUID
            let occurrenceID: UUID
            let setIDs: [UUID]
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                let context = container.mainContext
                let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
                let occurrence = try ScheduledWorkout.schedule(
                    template, on: today, now: now, in: context)
                let session = try WorkoutSession.start(
                    occurrence, at: now, in: Fixture.berlin, context: context
                ).session
                try session.updateLog(now: now + 60, in: context) { log in
                    try log.deferExercise(bench, at: now + 30)
                    let set = log.exercise(press)!.sets[0].id
                    try log.logSet(
                        set, of: press, repetitions: 10, weightKilograms: 30, at: now + 60)
                }
                sessionID = session.id
                occurrenceID = occurrence.id
                setIDs = try session.log().exercises.flatMap { $0.sets.map(\.id) }
            }

            // A context does not keep its container alive: hold on to the container.
            let container = try KinetfoldStore.makeContainer(at: .file(url))
            let context = container.mainContext
            let resumed = try #require(try WorkoutSession.inProgress(in: context))
            #expect(resumed.id == sessionID)
            let log = try resumed.log()
            #expect(log.exercises.flatMap { $0.sets.map(\.id) } == setIDs)
            #expect(log.exercise(bench)?.state == .deferred)
            #expect(log.exercise(press)?.sets[0].actualRepetitions == 10)
            #expect(log.exercise(press)?.sets[1].completedAt == nil)
            #expect(log.queue.map(\.plannedExerciseID) == [pullUp, press, bench])

            let occurrence = try #require(
                try context.fetch(
                    FetchDescriptor<ScheduledWorkout>(
                        predicate: #Predicate { $0.id == occurrenceID })
                ).first)
            let start = try WorkoutSession.start(
                occurrence, at: now + 3600, in: Fixture.berlin, context: context)
            guard case .resumed(let again) = start else {
                Issue.record("Expected the session to be resumed")
                return
            }
            #expect(again.id == sessionID)
        }
    }

    // MARK: History

    /// Editing the template, deleting it, and deleting the plan leave a finished
    /// session exactly as it was recorded.
    @Test func historySurvivesTemplateEditsAndDeletion() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: today, to: Fixture.date(2026, 12, 27), now: now, in: context)
        try plan.addWorkout(template, on: .monday, today: today, now: now, in: context)
        let occurrence = try #require(plan.scheduledWorkouts?.first)
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        try session.updateLog(now: now, in: context) { try $0.completeExercise(bench) }
        try session.finish(at: now + 3600, in: context)
        let recordedSnapshot = session.snapshotData
        let recordedLog = session.logData

        var edited = Fixture.strength
        edited.title = "Completely Different"
        try template.updateAndApplyToFutureOccurrences(edited, today: today, now: now, in: context)
        #expect(try session.snapshot() == Fixture.strength)
        #expect(try occurrence.snapshot() == Fixture.strength, "started occurrences are frozen")

        try context.commit { context.delete(template) }
        try context.commit { context.delete(plan) }

        let sessions = try store.fetchAll(WorkoutSession.self)
        #expect(sessions.count == 1)
        #expect(sessions.first?.snapshotData == recordedSnapshot)
        #expect(sessions.first?.logData == recordedLog)
        #expect(sessions.first?.title == "Upper Body")
        #expect(sessions.first?.status == .completed)
    }
}
