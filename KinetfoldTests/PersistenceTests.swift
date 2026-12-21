import Foundation
import SwiftData
import Testing

@testable import Kinetfold

/// The store itself: isolation from the user's data, restarts, unreadable stores,
/// atomic commits, and every relationship's delete rule.
@MainActor
struct PersistenceTests {
    private let store: TestStore
    private var context: ModelContext { store.context }
    private let now = TestClock.now
    private let today = TestClock.today

    init() throws { store = try TestStore() }

    // MARK: Store location

    /// The app hosts the unit tests, and its startup opens a store. In this process it
    /// must be an in-memory one, never the user's.
    @Test func testHostNeverOpensTheApplicationStore() {
        #expect(StoreLocation.forProcess() == .inMemory)
    }

    @Test func storeLocationForProcess() {
        #expect(StoreLocation.forProcess(arguments: [], environment: [:]) == .applicationDefault)
        #expect(
            StoreLocation.forProcess(arguments: [StoreLocation.inMemoryArgument], environment: [:])
                == .inMemory)
        #expect(
            StoreLocation.forProcess(
                arguments: [], environment: ["XCTestConfigurationFilePath": "/x"]) == .inMemory)
    }

    @Test func inMemoryStoresAreIsolated() throws {
        let other = try TestStore()
        try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        #expect(try other.fetchAll(WorkoutTemplate.self).isEmpty)
    }

    // MARK: Restarts and unreadable stores

    @Test func dataSurvivesReopeningTheStore() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            let templateID: UUID
            let planID: UUID
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                let context = container.mainContext
                let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
                let plan = try TrainingPlan.create(
                    name: "Base", from: today, to: Fixture.date(2027, 1, 31), now: now, in: context)
                try plan.addWorkout(template, on: .wednesday, today: today, now: now, in: context)
                templateID = template.id
                planID = plan.id
            }

            // A context does not keep its container alive: hold on to the container.
            let container = try KinetfoldStore.makeContainer(at: .file(url))
            let reopened = container.mainContext
            let templates = try reopened.fetch(FetchDescriptor<WorkoutTemplate>())
            #expect(templates.map(\.id) == [templateID])
            #expect(try templates.first?.snapshot() == Fixture.intervals)
            let plans = try reopened.fetch(FetchDescriptor<TrainingPlan>())
            #expect(plans.map(\.id) == [planID])
            #expect(plans.first?.entries?.count == 1)
            #expect(plans.first?.scheduledWorkouts?.count == 6)
        }
    }

    /// A store that cannot be opened produces an error, and the file is left exactly as
    /// it was, so no data is lost.
    @Test func unreadableStoreIsReportedAndPreserved() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            let garbage = Data("this is not a SQLite database".utf8)
            try garbage.write(to: url)

            #expect(throws: (any Error).self) {
                try KinetfoldStore.makeContainer(at: .file(url))
            }
            #expect(try Data(contentsOf: url) == garbage)
        }
    }

    // MARK: Atomic commits

    @Test func failedCommitRollsBackEveryChange() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        #expect(throws: InjectedFailure()) {
            try context.commit {
                template.name = "Changed"
                context.insert(
                    WorkoutTemplate(
                        name: "New", activityRaw: "running", customActivityName: nil, notes: "",
                        contentData: nil, now: now))
                throw InjectedFailure()
            }
        }
        #expect(!context.hasChanges)
        #expect(template.name == "Intervals")
        #expect(try store.fetchAll(WorkoutTemplate.self).count == 1)
    }

    /// A multi-entity operation that fails part-way leaves nothing behind: here the
    /// second template is unreadable, after the first one's occurrences were created.
    /// A reconciliation that fails after it has created occurrences leaves nothing
    /// behind: the whole transaction is rolled back.
    @Test func reconciliationFailingPartWayChangesNothing() throws {
        let good = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: today, to: Fixture.date(2026, 12, 27), now: now, in: context)
        try plan.addWorkout(good, on: .monday, today: today, now: now, in: context)
        #expect(plan.scheduledWorkouts?.count == 1)

        #expect(throws: InjectedFailure()) {
            try context.commit {
                plan.endDayKey = 20_270_110
                let summary = try plan.reconcile(today: today, now: now, in: context)
                #expect(summary.created == 2)
                throw InjectedFailure()
            }
        }
        #expect(!context.hasChanges)
        #expect(plan.endDayKey == 20_261_227)
        #expect(try store.fetchAll(ScheduledWorkout.self).count == 1)
    }

    /// A template that cannot be read does not stop the rest of the plan: its workouts
    /// are reported as unresolved, the others are generated, and nothing is overwritten.
    @Test func unreadableTemplateDoesNotStopTheRestOfThePlan() throws {
        let good = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let broken = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: today, to: Fixture.date(2026, 12, 27), now: now, in: context)
        try plan.addWorkout(good, on: .monday, today: today, now: now, in: context)
        try plan.addWorkout(broken, on: .monday, today: today, now: now, in: context)
        #expect(plan.scheduledWorkouts?.count == 2)

        try context.commit { broken.contentData = Data("corrupt".utf8) }
        let summary = try plan.changePeriod(
            from: today, to: Fixture.date(2027, 1, 10), today: today, now: now, in: context)
        #expect(summary.created == 2)
        #expect(summary.unresolved.count == 2)
        #expect(plan.endDayKey == 20_270_110)
        #expect(try store.fetchAll(ScheduledWorkout.self).count == 4)
        #expect(
            try store.fetchAll(ScheduledWorkout.self).allSatisfy { (try? $0.snapshot()) != nil })
    }

    /// Changes pending before an operation (a view edited a field, autosave has not run
    /// yet) are saved first, so a failing operation cannot discard them.
    @Test func failedOperationKeepsUnrelatedPendingChanges() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        template.notes = "Edited directly"
        #expect(context.hasChanges)

        #expect(throws: InjectedFailure()) {
            try context.commit {
                template.name = "Half-applied"
                throw InjectedFailure()
            }
        }
        #expect(template.notes == "Edited directly")
        #expect(template.name == "Intervals")
        let other = ModelContext(store.container)
        let stored = try other.fetch(FetchDescriptor<WorkoutTemplate>())
        #expect(stored.map(\.notes) == ["Edited directly"])
        #expect(stored.map(\.name) == ["Intervals"])
    }

    @Test func successfulOperationPersistsEveryChange() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: today, to: Fixture.date(2027, 1, 3), now: now, in: context)
        try plan.addWorkout(template, on: .monday, today: today, now: now, in: context)
        #expect(!context.hasChanges)

        let other = ModelContext(store.container)
        #expect(try other.fetch(FetchDescriptor<PlanEntry>()).count == 1)
        #expect(try other.fetch(FetchDescriptor<ScheduledWorkout>()).count == 2)
    }

    /// A real save failure, not a thrown domain error: the store is opened read-only, so
    /// SQLite refuses the write. The operation's changes are rolled back and the store
    /// is unchanged.
    @Test func storeSaveFailureRollsBackTheOperation() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                try WorkoutTemplate.create(Fixture.intervals, now: now, in: container.mainContext)
            }

            let schema = Schema(versionedSchema: SchemaV1.self)
            let readOnly = try ModelContainer(
                for: schema, migrationPlan: KinetfoldMigrationPlan.self,
                configurations: [
                    ModelConfiguration(
                        schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
                ])
            let context = readOnly.mainContext
            let template = try #require(try context.fetch(FetchDescriptor<WorkoutTemplate>()).first)

            var edited = Fixture.intervals
            edited.title = "Never Saved"
            #expect(throws: (any Error).self) {
                try template.update(to: edited, now: now, in: context)
            }
            #expect(throws: (any Error).self) {
                try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
            }
            #expect(!context.hasChanges)
            #expect(template.name == "Intervals")
            #expect(template.contentRevision == 0)
            #expect(try context.fetch(FetchDescriptor<WorkoutTemplate>()).count == 1)

            let reopened = try KinetfoldStore.makeContainer(at: .file(url))
            let stored = try reopened.mainContext.fetch(FetchDescriptor<WorkoutTemplate>())
            #expect(stored.map(\.name) == ["Intervals"])
        }
    }

    // MARK: Schema

    @Test func schemaVersionAndMigrationPlan() {
        #expect(SchemaV1.versionIdentifier == Schema.Version(1, 0, 0))
        #expect(
            Set(SchemaV1.models.map { String(describing: $0) }) == [
                "WorkoutTemplate", "TrainingPlan", "PlanEntry", "ScheduledWorkout",
                "WorkoutSession",
            ])
        #expect(
            KinetfoldMigrationPlan.schemas.map { ObjectIdentifier($0) } == [
                ObjectIdentifier(SchemaV1.self)
            ])
        #expect(KinetfoldMigrationPlan.stages.isEmpty)
        #expect(Schema(versionedSchema: SchemaV1.self).entities.count == 5)
    }

    /// CloudKit requires optional relationships with inverses, no `.deny` rules, and no
    /// unique attributes.
    @Test func everyRelationshipHasAnInverse() {
        for entity in Schema(versionedSchema: SchemaV1.self).entities {
            for relationship in entity.relationships {
                #expect(relationship.inverseName != nil, "\(entity.name).\(relationship.name)")
                #expect(relationship.isOptional, "\(entity.name).\(relationship.name)")
                #expect(relationship.deleteRule != .deny, "\(entity.name).\(relationship.name)")
            }
            for attribute in entity.attributes {
                #expect(!attribute.isUnique, "\(entity.name).\(attribute.name)")
            }
        }
    }

    // MARK: Delete rules

    /// Deleting a plan deletes its entries and schedule; sessions and templates remain.
    @Test func deletingAPlanKeepsSessionsAndTemplates() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: today, to: Fixture.date(2026, 12, 27), now: now, in: context)
        try plan.addWorkout(template, on: .monday, today: today, now: now, in: context)
        let occurrence = try #require(plan.scheduledWorkouts?.first)
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session
        try session.finish(at: now + 3600, in: context)

        try context.commit { context.delete(plan) }

        #expect(try store.fetchAll(TrainingPlan.self).isEmpty)
        #expect(try store.fetchAll(PlanEntry.self).isEmpty)
        #expect(try store.fetchAll(ScheduledWorkout.self).isEmpty)
        let sessions = try store.fetchAll(WorkoutSession.self)
        #expect(sessions.map(\.id) == [session.id])
        #expect(sessions.first?.scheduledWorkout == nil)
        #expect(try sessions.first?.snapshot() == Fixture.strength)
        #expect(try store.fetchAll(WorkoutTemplate.self).count == 1)
    }

    /// Deleting a template nullifies every reference; nothing that pointed to it is
    /// deleted, and each keeps its snapshot and the template's ID.
    @Test func deletingATemplateNullifiesReferences() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: today, to: Fixture.date(2026, 12, 27), now: now, in: context)
        let entry = try plan.addWorkout(template, on: .monday, today: today, now: now, in: context)
        let occurrence = try #require(plan.scheduledWorkouts?.first)
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session

        try context.commit { context.delete(template) }

        #expect(entry.template == nil)
        #expect(occurrence.template == nil)
        #expect(occurrence.sourceTemplateID == template.id)
        #expect(try occurrence.snapshot() == Fixture.strength)
        #expect(session.template == nil)
        #expect(session.sourceTemplateID == template.id)
        #expect(try session.snapshot() == Fixture.strength)
        #expect(try store.fetchAll(PlanEntry.self).count == 1)
        #expect(try store.fetchAll(ScheduledWorkout.self).count == 1)
        #expect(try store.fetchAll(WorkoutSession.self).count == 1)
    }

    @Test func deletingAnOccurrenceKeepsItsSessions() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let occurrence = try ScheduledWorkout.schedule(template, on: today, now: now, in: context)
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session

        try context.commit { context.delete(occurrence) }

        #expect(try store.fetchAll(WorkoutSession.self).map(\.id) == [session.id])
        #expect(session.scheduledWorkout == nil)
        #expect(template.scheduledWorkouts?.isEmpty == true)
    }

    @Test func deletingASessionKeepsTheOccurrence() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let occurrence = try ScheduledWorkout.schedule(template, on: today, now: now, in: context)
        let session = try WorkoutSession.start(
            occurrence, at: now, in: Fixture.berlin, context: context
        ).session

        try context.commit { context.delete(session) }

        #expect(occurrence.sessions?.isEmpty == true)
        #expect(template.sessions?.isEmpty == true)
        #expect(try store.fetchAll(ScheduledWorkout.self).count == 1)
    }

    @Test func deletingAnEntryKeepsItsOccurrences() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: today, to: Fixture.date(2026, 12, 27), now: now, in: context)
        let entry = try plan.addWorkout(template, on: .monday, today: today, now: now, in: context)

        try context.commit { context.delete(entry) }

        #expect(try store.fetchAll(PlanEntry.self).isEmpty)
        #expect(try store.fetchAll(ScheduledWorkout.self).count == 1)
        #expect(template.planEntries?.isEmpty == true)
    }

    // MARK: Identifiers

    @Test func domainIdentifiersAreStableAcrossSaves() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let id = template.id
        try context.commit { template.name = "Renamed" }
        let fetched = try context.fetch(
            FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.id == id }))
        #expect(fetched.count == 1)
        #expect(fetched.first?.name == "Renamed")
    }
}
