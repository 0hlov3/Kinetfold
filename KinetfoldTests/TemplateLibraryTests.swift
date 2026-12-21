import Foundation
import SwiftData
import Testing

@testable import Kinetfold

/// The template operations behind the workout library: saving every kind of content,
/// archiving, restoring, duplicating, and editing without side effects.
@MainActor
struct TemplateLibraryTests {
    private let store: TestStore
    private var context: ModelContext { store.context }
    private let now = TestClock.now
    private let later = TestClock.now.addingTimeInterval(3600)
    private let today = TestClock.today

    init() throws { store = try TestStore() }

    // MARK: Saving and reloading

    /// Every kind of content, including custom activities with exercises, survives a
    /// restart unchanged.
    @Test func everyContentVariantSurvivesARestart() throws {
        let customWithExercises = WorkoutSnapshot(
            title: "Circuit", activity: .custom, customActivityName: "Group Fitness",
            notes: "Studio", content: Fixture.strength.content)
        let customWithoutDuration = WorkoutSnapshot(
            title: "Mobility", activity: .custom, customActivityName: "Mobility",
            content: .general(GeneralWorkout()))
        let workouts =
            [
                Fixture.intervals, Fixture.strength, Fixture.bodyPump, customWithExercises,
                customWithoutDuration,
            ] + SampleWorkouts.all

        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            var ids: [UUID] = []
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                for workout in workouts {
                    ids.append(
                        try WorkoutTemplate.create(workout, now: now, in: container.mainContext).id)
                }
            }
            let container = try KinetfoldStore.makeContainer(at: .file(url))
            let templates = try container.mainContext.fetch(FetchDescriptor<WorkoutTemplate>())
            for (id, workout) in zip(ids, workouts) {
                let template = try #require(templates.first { $0.id == id })
                #expect(try template.snapshot() == workout)
            }
        }
    }

    /// The library allows several workouts with the same name.
    @Test func workoutsMayShareAName() throws {
        let first = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let second = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        #expect(first.id != second.id)
        #expect(try store.fetchAll(WorkoutTemplate.self).count == 2)
    }

    // MARK: Archiving

    @Test func archiveAndRestore() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        try template.archive(now: later, in: context)
        #expect(template.isArchived)
        #expect(template.updatedAt == later)
        #expect(template.contentRevision == 0)

        let evenLater = later.addingTimeInterval(60)
        try template.archive(now: evenLater, in: context)  // already archived: no change
        #expect(template.updatedAt == later)

        try template.restore(now: evenLater, in: context)
        #expect(!template.isArchived)
        #expect(template.updatedAt == evenLater)
        #expect(try template.snapshot() == Fixture.strength)
    }

    @Test func archivedStatusSurvivesARestart() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                let template = try WorkoutTemplate.create(
                    Fixture.bodyPump, now: now, in: container.mainContext)
                try template.archive(now: later, in: container.mainContext)
            }
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                let template = try #require(
                    try container.mainContext.fetch(FetchDescriptor<WorkoutTemplate>()).first)
                #expect(template.isArchived)
                try template.restore(now: later, in: container.mainContext)
            }
            let container = try KinetfoldStore.makeContainer(at: .file(url))
            let template = try #require(
                try container.mainContext.fetch(FetchDescriptor<WorkoutTemplate>()).first)
            #expect(!template.isArchived)
        }
    }

    /// Archiving does not affect what is scheduled.
    @Test func archivingKeepsScheduledWorkouts() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let occurrence = try ScheduledWorkout.schedule(template, on: today, now: now, in: context)
        try template.archive(now: later, in: context)
        #expect(occurrence.template?.id == template.id)
        #expect(try occurrence.snapshot() == Fixture.intervals)
    }

    // MARK: Duplicating

    @Test func duplicateGetsFreshIdentifiersAndKeepsExerciseDefinitions() throws {
        let original = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let copy = try original.duplicate(title: "Upper Body Copy", now: later, in: context)

        #expect(copy.id != original.id)
        #expect(copy.name == "Upper Body Copy")
        #expect(copy.createdAt == later)
        #expect(copy.contentRevision == 0)
        let exercises = try #require(try copy.snapshot().content.strength?.exercises)
        let originals = Fixture.strength.content.strength!.exercises
        #expect(exercises.map(\.name) == originals.map(\.name))
        #expect(exercises.map(\.exerciseDefinitionID) == originals.map(\.exerciseDefinitionID))
        #expect(Set(exercises.map(\.id)).isDisjoint(with: originals.map(\.id)))
        // The original is untouched.
        #expect(try original.snapshot() == Fixture.strength)
        #expect(original.updatedAt == now)
    }

    @Test func duplicateOfEnduranceWorkoutHasUniqueNewIDs() throws {
        let original = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let copy = try original.duplicate(title: "Intervals Copy", now: later, in: context)
        let snapshot = try copy.snapshot()
        #expect(snapshot.validate().isEmpty)
        #expect(snapshot.content != Fixture.intervals.content)
        #expect(
            EnduranceSummary(snapshot.content.endurance!)
                == EnduranceSummary(Fixture.intervals.content.endurance!))
    }

    /// A template whose content cannot be read is not copied, and nothing is created.
    @Test func duplicateOfUnreadableTemplateCreatesNothing() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let unreadable = Data(#"{"formatVersion": 99, "payload": {}}"#.utf8)
        template.contentData = unreadable
        try context.save()

        #expect(throws: PayloadError.unsupportedFormatVersion(99)) {
            try template.duplicate(title: "Copy", now: later, in: context)
        }
        #expect(try store.fetchAll(WorkoutTemplate.self).count == 1)
        #expect(template.contentData == unreadable)
    }

    // MARK: Editing

    /// Saving an editor without changes keeps the revision and the timestamp.
    @Test func unchangedUpdateKeepsRevisionAndTimestamps() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let data = template.contentData
        try template.update(to: Fixture.intervals, now: later, in: context)
        #expect(template.contentRevision == 0)
        #expect(template.updatedAt == now)
        #expect(template.createdAt == now)
        #expect(template.contentData == data)
        #expect(!context.hasChanges)
    }

    @Test func changedUpdateIncrementsRevision() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        var changed = Fixture.intervals
        changed.notes = "Track"
        try template.update(to: changed, now: later, in: context)
        #expect(template.contentRevision == 1)
        #expect(template.updatedAt == later)
    }

    /// An invalid definition is rejected even if nothing else changed.
    @Test func invalidUpdateIsRejected() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        var invalid = Fixture.intervals
        invalid.title = " "
        #expect(throws: ValidationError.self) {
            try template.update(to: invalid, now: later, in: context)
        }
        #expect(template.name == "Intervals")
        #expect(template.contentRevision == 0)
    }

    /// Editing a template in the library never changes a scheduled workout.
    @Test func editingKeepsScheduledSnapshots() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let occurrence = try ScheduledWorkout.schedule(
            template, on: today.adding(days: 2)!, now: now, in: context)
        let scheduledData = occurrence.snapshotData

        var changed = Fixture.intervals
        changed.title = "Track Intervals"
        changed.content = .endurance(
            EnduranceWorkout(blocks: [.step(.makeDefault(phase: .active, for: .running))]))
        try template.update(to: changed, now: later, in: context)

        #expect(occurrence.snapshotData == scheduledData)
        #expect(try occurrence.snapshot() == Fixture.intervals)
        #expect(occurrence.sourceTemplateRevision == 0)
        #expect(occurrence.updatedAt == now)
        #expect(template.eligibleOccurrences(from: today).map(\.id) == [occurrence.id])
    }

    // MARK: Sample data

    /// The app's real store never receives sample workouts, whatever the arguments say.
    @Test func sampleDataIsOnlyForInMemoryStores() {
        let argument = [SampleWorkouts.launchArgument]
        #expect(SampleWorkouts.shouldSeed(location: .inMemory, arguments: argument))
        #expect(!SampleWorkouts.shouldSeed(location: .inMemory, arguments: []))
        #expect(!SampleWorkouts.shouldSeed(location: .applicationDefault, arguments: argument))
        #expect(
            !SampleWorkouts.shouldSeed(
                location: .file(URL(filePath: "/tmp/x.store")), arguments: argument))
        // Launched normally, the app picks the real store, so it cannot seed it.
        #expect(
            StoreLocation.forProcess(arguments: argument, environment: [:])
                == .applicationDefault)
    }

    /// The unit-test host launches without the argument: its store stays empty.
    @Test func testHostStoreHasNoSampleData() {
        #expect(!ProcessInfo.processInfo.arguments.contains(SampleWorkouts.launchArgument))
    }

    @Test func sampleWorkoutsAreValid() throws {
        #expect(SampleWorkouts.all.count == 6)
        for workout in SampleWorkouts.all {
            #expect(workout.validate().isEmpty, "\(workout.title)")
        }
        let container = try SampleWorkouts.makeContainer()
        let templates = try container.mainContext.fetch(FetchDescriptor<WorkoutTemplate>())
        #expect(Set(templates.map(\.name)) == Set(SampleWorkouts.all.map(\.title)))
    }
}
