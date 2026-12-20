import Foundation
import Testing

@testable import Kinetfold

struct SessionLogTests {
    private let bench = Fixture.id(11)
    private let pullUp = Fixture.id(12)
    private let press = Fixture.id(13)
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func freshLog() -> SessionLog { SessionLog(for: Fixture.strength.content) }

    private func firstSet(_ log: SessionLog, _ exercise: UUID) -> UUID {
        log.exercise(exercise)!.sets[0].id
    }

    @Test func freshLogCopiesPlannedValuesPerSet() throws {
        let log = freshLog()
        #expect(log.exercises.map(\.plannedExerciseID) == [bench, pullUp, press])
        let benchLog = try #require(log.exercise(bench))
        #expect(benchLog.state == .pending)
        #expect(benchLog.exerciseDefinitionID == Fixture.benchPressDefinition)
        #expect(benchLog.sets.count == 3)
        #expect(
            benchLog.sets.allSatisfy {
                $0.plannedRepetitions == 8 && $0.plannedWeightKilograms == 60
            })
        #expect(Set(benchLog.sets.map(\.id)).count == 3)
        #expect(SessionLog(for: Fixture.intervals.content).exercises.isEmpty)
    }

    @Test func exercisesCanBeCompletedInAnyOrder() throws {
        var log = freshLog()
        try log.completeExercise(press)
        try log.completeExercise(bench)
        #expect(log.exercise(press)?.state == .completed)
        #expect(log.exercise(pullUp)?.state == .pending)
        #expect(log.exercises.map(\.plannedExerciseID) == [bench, pullUp, press])
    }

    @Test func deferAndResume() throws {
        var log = freshLog()
        try log.deferExercise(bench, at: now)
        #expect(log.exercise(bench)?.state == .deferred)
        #expect(log.exercise(bench)?.deferredAt == now)
        try log.resumeExercise(bench)
        #expect(log.exercise(bench)?.state == .pending)
        #expect(log.exercise(bench)?.deferredAt == nil)
    }

    @Test func loggingASetOfADeferredExerciseReturnsToIt() throws {
        var log = freshLog()
        try log.deferExercise(bench, at: now)
        try log.logSet(
            firstSet(log, bench), of: bench, repetitions: 8, weightKilograms: 60,
            at: now + 60)
        #expect(log.exercise(bench)?.state == .pending)
    }

    @Test func deferredIsNotSkipped() throws {
        var log = freshLog()
        try log.deferExercise(bench, at: now)
        try log.skipExercise(pullUp)
        #expect(log.exercise(bench)?.state == .deferred)
        #expect(log.exercise(pullUp)?.state == .skipped)
        #expect(throws: SessionLogError.invalidTransition(from: .skipped, action: .defer)) {
            try log.deferExercise(pullUp, at: now)
        }
        #expect(throws: SessionLogError.invalidTransition(from: .skipped, action: .logSet)) {
            try log.logSet(
                firstSet(log, pullUp), of: pullUp, repetitions: 1, weightKilograms: nil, at: now)
        }
        try log.reopenExercise(pullUp)
        #expect(log.exercise(pullUp)?.state == .pending)
    }

    @Test func invalidTransitionsLeaveTheLogUnchanged() throws {
        var log = freshLog()
        let before = log
        #expect(throws: SessionLogError.invalidTransition(from: .pending, action: .resume)) {
            try log.resumeExercise(bench)
        }
        #expect(throws: SessionLogError.invalidTransition(from: .pending, action: .reopen)) {
            try log.reopenExercise(bench)
        }
        #expect(throws: SessionLogError.unknownExercise(Fixture.id(99))) {
            try log.completeExercise(Fixture.id(99))
        }
        #expect(throws: SessionLogError.unknownSet(Fixture.id(99))) {
            try log.logSet(Fixture.id(99), of: bench, repetitions: 5, weightKilograms: nil, at: now)
        }
        #expect(log == before)
    }

    @Test func recordsActualValuesIndependentlyOfPlannedOnes() throws {
        var log = freshLog()
        let set = firstSet(log, bench)
        try log.logSet(set, of: bench, repetitions: 0, weightKilograms: 62.5, at: now)
        let logged = try #require(log.exercise(bench)?.sets.first)
        #expect(logged.actualRepetitions == 0)
        #expect(logged.actualWeightKilograms == 62.5)
        #expect(logged.plannedRepetitions == 8)
        #expect(logged.plannedWeightKilograms == 60)
        #expect(logged.completedAt == now)
    }

    @Test func setsCanBeCorrectedClearedAddedAndRemoved() throws {
        var log = freshLog()
        let set = firstSet(log, bench)
        try log.logSet(set, of: bench, repetitions: 8, weightKilograms: 60, at: now)
        try log.logSet(set, of: bench, repetitions: 7, weightKilograms: 60, at: now + 30)
        #expect(log.exercise(bench)?.sets[0].actualRepetitions == 7)
        #expect(log.exercise(bench)?.sets[0].completedAt == now, "correction keeps the time")

        try log.clearSet(set, of: bench)
        #expect(log.exercise(bench)?.sets[0].completedAt == nil)
        #expect(log.exercise(bench)?.hasLoggedSets == false)

        let extra = try log.addSet(to: bench)
        #expect(log.exercise(bench)?.sets.count == 4)
        #expect(log.exercise(bench)?.sets.last?.plannedRepetitions == nil)
        try log.removeSet(extra, from: bench)
        try log.removeSet(set, from: bench)
        #expect(log.exercise(bench)?.sets.count == 2)
        #expect(!(log.exercise(bench)?.sets.contains { $0.id == set } ?? true))
    }

    @Test func rejectsInvalidRecordedValues() {
        var log = freshLog()
        let set = firstSet(log, bench)
        #expect(throws: SessionLogError.invalid([.init(.negative)])) {
            try log.logSet(set, of: bench, repetitions: -1, weightKilograms: nil, at: now)
        }
        #expect(throws: SessionLogError.invalid([.init(.nonFiniteValue)])) {
            try log.logSet(set, of: bench, repetitions: 5, weightKilograms: .infinity, at: now)
        }
        #expect(throws: SessionLogError.invalid([.init(.negative)])) {
            try log.recordSummary(elapsedSeconds: -1, distanceMeters: nil)
        }
    }

    @Test func queueShowsPendingThenDeferredInDeferralOrderThenDone() throws {
        var log = freshLog()
        try log.deferExercise(press, at: now)
        try log.deferExercise(bench, at: now + 10)
        #expect(log.queue.map(\.plannedExerciseID) == [pullUp, press, bench])
        try log.completeExercise(pullUp)
        #expect(log.queue.map(\.plannedExerciseID) == [press, bench, pullUp])
        try log.resumeExercise(bench)
        #expect(log.queue.map(\.plannedExerciseID) == [bench, press, pullUp])
    }
}
