import Foundation
import SwiftData

/// Version 1 of the persistent schema.
///
/// The models are nested in a `VersionedSchema` from the first release. When the schema
/// changes, `SchemaV2` gets copies of the changed models and `KinetfoldMigrationPlan`
/// gets a stage that converts the data, while the V1 definitions stay as they were.
/// The rest of the app uses the top-level type aliases below, so only these aliases move
/// to the new version.
///
/// CloudKit compatibility rules (sync is not enabled, but the schema allows it):
/// - every stored property is optional or has a default value
/// - no `@Attribute(.unique)`: identity is the `id` UUID, unique by construction
/// - every relationship is optional and has an inverse
///
/// Enums are stored as their raw values (`statusRaw`) with a typed accessor in an
/// extension: `#Predicate` can filter on a plain string or integer, and a raw value
/// written by a newer app version is preserved instead of failing to load.
///
/// Isolation: `SchemaV1` is `nonisolated`, so the models nested in it are too, instead of
/// being main-actor isolated through the target's default. They are not `Sendable`, so
/// the compiler keeps each model inside the isolation domain of the context it came from
/// (the main actor for the main context, a `@ModelActor` for a background context). To
/// hand a model to another actor, pass its `persistentModelID` and fetch it there.
nonisolated enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [
            WorkoutTemplate.self, TrainingPlan.self, PlanEntry.self, ScheduledWorkout.self,
            WorkoutSession.self,
        ]
    }
}

typealias WorkoutTemplate = SchemaV1.WorkoutTemplate
typealias TrainingPlan = SchemaV1.TrainingPlan
typealias PlanEntry = SchemaV1.PlanEntry
typealias ScheduledWorkout = SchemaV1.ScheduledWorkout
typealias WorkoutSession = SchemaV1.WorkoutSession

/// The migration plan. Version 1 needs no stages.
nonisolated enum KinetfoldMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

extension SchemaV1 {
    /// A reusable workout definition in the library, independent of any plan.
    ///
    /// Editing a template never changes scheduled workouts or sessions: they hold their
    /// own snapshots. `contentRevision` counts content edits so a scheduled workout can
    /// tell whether its snapshot is older than the template.
    @Model
    final class WorkoutTemplate {
        /// Stable domain identifier. Kept by scheduled workouts and sessions even after
        /// the template is deleted.
        var id: UUID = UUID()
        var name: String = ""
        var activityRaw: String = ActivityKind.running.rawValue
        var customActivityName: String?
        var notes: String = ""
        /// `WorkoutContent` as a versioned JSON envelope. If it cannot be decoded, it is
        /// left untouched.
        var contentData: Data?
        var contentRevision: Int = 0
        /// Hidden from the library, but still usable by the plans that reference it.
        var isArchived: Bool = false
        var createdAt: Date = Date.distantPast
        var updatedAt: Date = Date.distantPast

        @Relationship(deleteRule: .nullify, inverse: \PlanEntry.template)
        var planEntries: [PlanEntry]? = []
        @Relationship(deleteRule: .nullify, inverse: \ScheduledWorkout.template)
        var scheduledWorkouts: [ScheduledWorkout]? = []
        @Relationship(deleteRule: .nullify, inverse: \WorkoutSession.template)
        var sessions: [WorkoutSession]? = []

        init(
            id: UUID = UUID(), name: String, activityRaw: String, customActivityName: String?,
            notes: String, contentData: Data?, now: Date
        ) {
            self.id = id
            self.name = name
            self.activityRaw = activityRaw
            self.customActivityName = customActivityName
            self.notes = notes
            self.contentData = contentData
            self.createdAt = now
            self.updatedAt = now
        }
    }

    /// A training period with a repeating weekly pattern.
    @Model
    final class TrainingPlan {
        var id: UUID = UUID()
        var name: String = ""
        var notes: String = ""
        /// `LocalDate.dayKey` of the first day.
        var startDayKey: Int = 0
        /// `LocalDate.dayKey` of the last day (inclusive).
        var endDayKey: Int = 0
        var cycleLengthInWeeks: Int = 1
        /// `ISOWeekday.rawValue` the cycle weeks start on; see `PlanPattern`.
        var weekStartRaw: Int = ISOWeekday.monday.rawValue
        var isArchived: Bool = false
        var createdAt: Date = Date.distantPast
        var updatedAt: Date = Date.distantPast

        @Relationship(deleteRule: .cascade, inverse: \PlanEntry.plan)
        var entries: [PlanEntry]? = []
        /// Deleting a plan deletes its schedule. Sessions survive: their link to the
        /// scheduled workout is nullified.
        @Relationship(deleteRule: .cascade, inverse: \ScheduledWorkout.plan)
        var scheduledWorkouts: [ScheduledWorkout]? = []

        init(
            id: UUID = UUID(), name: String, startDayKey: Int, endDayKey: Int,
            cycleLengthInWeeks: Int, weekStartRaw: Int, now: Date
        ) {
            self.id = id
            self.name = name
            self.startDayKey = startDayKey
            self.endDayKey = endDayKey
            self.cycleLengthInWeeks = cycleLengthInWeeks
            self.weekStartRaw = weekStartRaw
            self.createdAt = now
            self.updatedAt = now
        }
    }

    /// One slot of a plan's pattern: "in cycle week n, on weekday w, do template T", or
    /// rest.
    @Model
    final class PlanEntry {
        var id: UUID = UUID()
        var kindRaw: String = OccurrenceKind.workout.rawValue
        var weekIndex: Int = 0
        var isoWeekday: Int = ISOWeekday.monday.rawValue
        var orderInDay: Int = 0
        /// `LocalTime.minuteOfDay`; `nil` means no planned time.
        var minuteOfDay: Int?

        var plan: TrainingPlan?
        var template: WorkoutTemplate?

        init(
            id: UUID = UUID(), kindRaw: String, weekIndex: Int, isoWeekday: Int, orderInDay: Int,
            minuteOfDay: Int?
        ) {
            self.id = id
            self.kindRaw = kindRaw
            self.weekIndex = weekIndex
            self.isoWeekday = isoWeekday
            self.orderInDay = orderInDay
            self.minuteOfDay = minuteOfDay
        }
    }

    /// One workout (or rest day) on one calendar day, with its own snapshot.
    ///
    /// Owns the planning state (planned, skipped, cancelled). Execution state belongs to
    /// its sessions.
    @Model
    final class ScheduledWorkout {
        var id: UUID = UUID()
        var kindRaw: String = OccurrenceKind.workout.rawValue
        var statusRaw: String = PlanningStatus.planned.rawValue
        /// `LocalDate.dayKey` of the day it is scheduled on.
        var dayKey: Int = 0
        /// The day it was generated or first scheduled for. Differs from `dayKey` after
        /// rescheduling.
        var originalDayKey: Int = 0
        var orderInDay: Int = 0
        var minuteOfDay: Int?
        /// The plan entry that generated it; `nil` if it was scheduled by hand.
        var sourceEntryID: UUID?
        /// The template the snapshot was taken from. Kept after the template is deleted.
        var sourceTemplateID: UUID?
        /// The template's `contentRevision` when the snapshot was taken.
        var sourceTemplateRevision: Int?
        /// `WorkoutSnapshot` as a versioned JSON envelope; `nil` for rest days.
        var snapshotData: Data?
        /// The user edited this occurrence's workout; template changes no longer apply.
        var isCustomized: Bool = false
        /// The user moved this occurrence (day, time, or order); regenerating the plan
        /// leaves it alone.
        var isRescheduled: Bool = false
        var createdAt: Date = Date.distantPast
        var updatedAt: Date = Date.distantPast

        var plan: TrainingPlan?
        var template: WorkoutTemplate?
        @Relationship(deleteRule: .nullify, inverse: \WorkoutSession.scheduledWorkout)
        var sessions: [WorkoutSession]? = []

        init(
            id: UUID = UUID(), kindRaw: String, dayKey: Int, orderInDay: Int, minuteOfDay: Int?,
            now: Date
        ) {
            self.id = id
            self.kindRaw = kindRaw
            self.dayKey = dayKey
            self.originalDayKey = dayKey
            self.orderInDay = orderInDay
            self.minuteOfDay = minuteOfDay
            self.createdAt = now
            self.updatedAt = now
        }
    }

    /// One attempt at a workout. History: its snapshot never changes after it starts.
    @Model
    final class WorkoutSession {
        var id: UUID = UUID()
        var statusRaw: String = SessionStatus.inProgress.rawValue
        var startedAt: Date = Date.distantPast
        var endedAt: Date?
        /// When the session or its log last changed. Every log change saves, so after a
        /// crash this tells how fresh the restored state is.
        var updatedAt: Date = Date.distantPast
        /// The time zone the session started in, to show local times in history.
        var timeZoneIdentifier: String = "UTC"
        /// `LocalDate.dayKey` of the start, in that time zone.
        var dayKey: Int = 0
        /// Copied from the snapshot so history queries need not decode JSON.
        var title: String = ""
        var activityRaw: String = ActivityKind.running.rawValue
        /// The frozen `WorkoutSnapshot`, versioned JSON.
        var snapshotData: Data?
        /// The `SessionLog`, versioned JSON. Saved after every change.
        var logData: Data?
        /// The template the workout came from. Kept after the template is deleted, so
        /// history can still group sessions of the same workout.
        var sourceTemplateID: UUID?

        var template: WorkoutTemplate?
        /// The occurrence this session is an attempt at; `nil` for ad hoc sessions and
        /// after the occurrence (or its plan) is deleted.
        var scheduledWorkout: ScheduledWorkout?

        init(
            id: UUID = UUID(), startedAt: Date, timeZoneIdentifier: String, dayKey: Int,
            title: String, activityRaw: String, snapshotData: Data?, logData: Data?
        ) {
            self.id = id
            self.startedAt = startedAt
            self.updatedAt = startedAt
            self.timeZoneIdentifier = timeZoneIdentifier
            self.dayKey = dayKey
            self.title = title
            self.activityRaw = activityRaw
            self.snapshotData = snapshotData
            self.logData = logData
        }
    }
}
