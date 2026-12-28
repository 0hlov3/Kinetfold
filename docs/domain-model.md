# Domain model and persistence

This document describes what Kinetfold stores and the rules that keep it correct. The
code is in `Kinetfold/Models/` (plain values and pure logic) and
`Kinetfold/Persistence/` (SwiftData models and the operations on them).

## Three layers

| Layer | Type | What it is | State it owns |
| --- | --- | --- | --- |
| Definition | `WorkoutTemplate` | A reusable workout in the library | archived or not |
| Plan | `ScheduledWorkout` | One workout or rest day on one calendar day | planned, skipped, cancelled |
| Execution | `WorkoutSession` | One attempt at a workout | in progress, completed, cancelled |

`TrainingPlan` and `PlanEntry` describe a repeating pattern that generates
`ScheduledWorkout` rows. Occurrences can also be scheduled by hand, with or without a plan.

```mermaid
erDiagram
    TrainingPlan ||--o{ PlanEntry : "entries (cascade)"
    TrainingPlan |o--o{ ScheduledWorkout : "scheduledWorkouts (cascade)"
    WorkoutTemplate |o--o{ PlanEntry : "planEntries (nullify)"
    WorkoutTemplate |o--o{ ScheduledWorkout : "scheduledWorkouts (nullify)"
    WorkoutTemplate |o--o{ WorkoutSession : "sessions (nullify)"
    ScheduledWorkout |o--o{ WorkoutSession : "sessions (nullify)"

    WorkoutTemplate {
        UUID id
        String name
        String activityRaw
        String customActivityName "optional"
        Data contentData "WorkoutContent, versioned JSON"
        Int contentRevision
        Bool isArchived
    }
    TrainingPlan {
        UUID id
        String name
        Int startDayKey "yyyymmdd"
        Int endDayKey "yyyymmdd, inclusive"
        Int cycleLengthInWeeks "1...52"
        Int weekStartRaw "ISO weekday"
        Bool isArchived
    }
    PlanEntry {
        UUID id
        String kindRaw "workout | rest"
        Int weekIndex
        Int isoWeekday "1 = Monday"
        Int orderInDay
        Int minuteOfDay "optional"
    }
    ScheduledWorkout {
        UUID id
        String kindRaw "workout | rest"
        String statusRaw "planned | skipped | cancelled"
        Int dayKey
        Int originalDayKey
        Int orderInDay
        Int minuteOfDay "optional"
        UUID sourceEntryID "optional"
        UUID sourceTemplateID "optional"
        Int sourceTemplateRevision "optional"
        Data snapshotData "WorkoutSnapshot; nil for rest"
        Bool isCustomized
        Bool isRescheduled
    }
    WorkoutSession {
        UUID id
        String statusRaw "inProgress | completed | cancelled"
        Date startedAt
        Date endedAt "optional"
        String timeZoneIdentifier
        Int dayKey
        String title
        String activityRaw
        Data snapshotData "frozen WorkoutSnapshot"
        Data logData "SessionLog"
        UUID sourceTemplateID "optional"
        Date updatedAt
    }
```

Every model has a stable `id: UUID`. `PersistentIdentifier` is not used as a domain
identifier: it is temporary until the first save and differs between stores. Every model
has `updatedAt`; all but sessions (which have `startedAt`) have `createdAt`.

### Bookkeeping fields

Some stored fields exist only to make a rule decidable. Each has one owner that writes it.

| Field | Owner, written by | Purpose | Why it is stored |
| --- | --- | --- | --- |
| `WorkoutTemplate.contentRevision` | `WorkoutTemplate.update…`: +1 per successful content edit, never decreases | Tells whether an occurrence's snapshot predates the template's current content | Comparing snapshots would decode every occurrence; the revision is one integer comparison and also lets the UI say "template changed since scheduled" |
| `ScheduledWorkout.sourceTemplateRevision` | Set whenever the occurrence takes a snapshot of its template (scheduling, reconciliation, applying changes) | The other half of the comparison above | Once the template is edited, the revision a snapshot came from cannot be reconstructed |
| `ScheduledWorkout.sourceTemplateID` | Set with the snapshot | Which template the snapshot came from | The `template` relationship becomes `nil` when the template is deleted; the ID survives |
| `ScheduledWorkout.isCustomized` | `customize`; never cleared | Template changes no longer apply to this occurrence | It is a user decision, not derivable from the data |
| `ScheduledWorkout.isRescheduled` | `reschedule` (day, time, or order changed by the user); never cleared | Regeneration must not move the occurrence back | Not derivable from `dayKey != originalDayKey`: a changed time or order, or a move back to the original day, is also a user decision that regeneration must keep |
| `ScheduledWorkout.originalDayKey` | Set at creation, never changed | With `sourceEntryID`, the occurrence's identity in the pattern | The day it was generated for is otherwise lost after rescheduling |
| `WorkoutSession.title`, `activityRaw` | Set at start from the frozen snapshot | History lists and filters without decoding JSON | Copies of an immutable snapshot, so they cannot diverge |
| `WorkoutSession.sourceTemplateID` | Set at start | Groups sessions of the same workout after the template is deleted | The relationship does not survive deletion |
| `updatedAt` (all models) | Every operation that changes the model | When it last changed; for a session, how fresh the state restored after a crash is | Cheap, and needed for "recently edited" ordering and stale-session prompts |

A session does not store the ID of its scheduled workout separately: once the
occurrence is deleted, the ID would point at nothing.

## Structured content: values, not entities

Workout structure (steps, repeat blocks, exercises) and session logs are `Codable`
value types stored as JSON in a `Data` attribute, not SwiftData entities:

- Arrays keep their order. SwiftData to-many relationships are unordered, so entities
  would need index fields, renumbering, and sorting on every read.
- A copy is an assignment. Snapshots of a workout cannot share state with the original.
- The types are tested without a database.
- New optional fields need no schema migration.

The cost: SwiftData cannot query inside the JSON. Queries that need it (for example,
progress of one exercise across sessions) decode in memory; if that becomes slow, an
additional entity can be added.

`WorkoutSnapshot` is the complete definition: title, activity, custom activity name,
notes, and `WorkoutContent`:

```
WorkoutContent
├── endurance: [EnduranceBlock]        running, cycling
│   ├── step(WorkoutStep)              phase, goal (time | distance | open), target?
│   └── repeated(RepeatBlock)          count × [WorkoutStep], one level, no nesting
├── strength: [PlannedExercise]        strength; also allowed for custom activities
└── general(plannedDurationSeconds?)   custom activities such as BodyPump or archery
```

### Stored format

Every payload is an envelope: `{"formatVersion": 1, "payload": {...}}`
(`PayloadCoding`). Enums with associated values are encoded by hand with a stable `type`
field, for example `{"type": "distance", "meters": 1000}`, so renaming a Swift case does
not change the format. Raw values of plain enums (`"warmUp"`, `"deferred"`) are written
out explicitly in the source. Dates are seconds since 2001-01-01 as a `Double`.

Rules:

- An unknown `type` or raw value is an error, never a guess.
- A `formatVersion` newer than the app supports is `PayloadError.unsupportedFormatVersion`.
- Bytes that cannot be decoded are never overwritten. Operations that would replace them
  skip them (`TemplatePropagation.unreadable`) or fail before writing.
- Bump `currentFormatVersion` whenever an older app version could not read a new
  document without losing information, for example a new enum case or a new field that
  matters. Add decoding for the old version in `PayloadCoding.decode`.
- The JSON fixtures in `KinetfoldTests/PayloadCodingTests.swift` must keep decoding.
  Never edit one to make a test pass.

### Repeat blocks

A repeat block runs all its steps in every repetition, including the last: in
5 × (1000 m, 2 min recovery), the recovery also runs after the fifth interval. To leave
it out, put the last interval after the block. `EnduranceWorkout.expanded()` unrolls the
blocks; each executed step is identified by `ExpandedStepID(stepID, repetition)`, unique
because step IDs are unique within a workout (validated).

Bounds: repeat count 1…100, at most 1000 expanded steps.

### Strength exercises

An exercise has three identities:

- `PlannedExercise.exerciseDefinitionID` (optional): what the exercise *is*, shared
  across templates, so analytics can group "bench press" without comparing names. There
  is no exercise catalog yet; the editor will reuse IDs when it copies an exercise.
- `PlannedExercise.id`: this exercise in this workout. Session logs refer to it.
- `ExerciseLog`: what was done for it in one session.

## Snapshots and editing

```mermaid
flowchart LR
    T[WorkoutTemplate] -- "snapshot when scheduled" --> S[ScheduledWorkout]
    S -- "frozen copy at start" --> X[WorkoutSession]
    T -- "snapshot at start (ad hoc)" --> X
    T -. "explicit: apply to future occurrences" .-> S
```

- Scheduling copies the template into the occurrence (`snapshotData`, with
  `sourceTemplateID` and `sourceTemplateRevision`).
- **Editing a template changes nothing else** (`WorkoutTemplate.update`). An update with
  a definition equal to the stored one is a no-op: `contentRevision` and `updatedAt` stay
  as they are, so saving an editor without changes does not make scheduled workouts look
  outdated.
- **Duplicating** (`WorkoutTemplate.duplicate`) creates a new template from the decoded
  snapshot. Steps, repeat blocks, and exercises get new IDs; `exerciseDefinitionID` is
  kept. A template whose content cannot be read is not duplicated.
- Applying changes is explicit: `applyToFutureOccurrences` or
  `updateAndApplyToFutureOccurrences` (one transaction). It updates occurrences that are
  on or after today, planned, workouts, not customized, have no session, and are older
  than the template's `contentRevision`. Rescheduled occurrences are still eligible:
  moving a workout does not change its content.
  Before the user chooses, `updateImpact(from:afterEditing:)` counts the future
  occurrences the update would reach and the ones it leaves alone (customized, started,
  skipped, unreadable), with the same rules; the workout editor shows the choice
  "Update Template Only" or "Update Template and N Scheduled Workouts", and the
  workout's menu can apply a template-only edit later.
- Customizing an occurrence (`ScheduledWorkout.customize`) sets `isCustomized`; template
  changes no longer apply to it. Replacing an occurrence's workout with another template
  (`ScheduledWorkout.replace(with:)`) does the same for an occurrence from a plan, so the
  plan does not put its own workout back; one added by hand simply follows its new
  template.
- Starting a session copies the occurrence's snapshot, or the template's for an ad hoc
  session. That copy never changes. History never reads a template.

## Plans and occurrences

### Cycle anchoring

Cycle week 0 is the calendar week, starting on the plan's `weekStart`, that contains the
start day. A plan with Monday weeks that starts on Thursday 24 December anchors on Monday
21 December; slots on 21 to 23 December produce nothing. `weekStart` is stored with the
plan, so changing the device's region never shifts an existing plan.

### Generation and reconciliation

Occurrences are stored, one row per day and slot, which keeps "what is on day D" a plain
query. Plans are limited to 731 days (two years).

Every pattern change (`addWorkout`, `addRestDay`, `changeTemplate`, `removeEntry`,
`changePeriod`) reconciles in the same transaction. The rules
(`OccurrenceReconciler`):

- Only days from `today` on are touched. Past occurrences are never created, changed, or
  removed.
- An occurrence is identified by (`sourceEntryID`, `originalDayKey`). If one exists, it is
  never created again, whatever happened to it.
- Only **untouched** occurrences (planned, not customized, not rescheduled, no sessions)
  are updated or removed automatically. Skipped, cancelled, moved, customized, started,
  and completed ones are kept.
- Occurrences scheduled by hand (no `sourceEntryID`) are never touched.

Running reconciliation again changes nothing (idempotent).

**Unreadable templates.** Reconciliation never needs a template it cannot read
(`OccurrenceReconciler.plan`):

- A workout that would be created from an unreadable template is not created. It is
  reported in `ReconciliationSummary.unresolved` and generated by a later reconciliation
  once the template can be read again.
- An existing occurrence is never switched to an unreadable template; its snapshot stays.
  Changes that keep its template (time, order) still apply.
- Nothing is removed because a template is unreadable: the slot still asks for its
  occurrences.

The rest of the plan is reconciled as usual, so one unreadable template does not block a
plan.

### Plan drafts and previews

The plan editor works on a `PlanDraft` (plain values, like `WorkoutDraft`).
`TrainingPlan.save(_:to:…)` writes the whole draft in one transaction: plan fields,
entries, and reconciliation.

- Entries are matched to slots by ID and updated in place, so a slot whose time,
  template, or position changes keeps its occurrences' identity (`OccurrenceKey`).
  Entries this app cannot read are kept as they are.
- Validation (`PlanDraft.validate`) rejects an empty name, an invalid period or cycle, a
  workout slot without a workout or with a deleted one, and an unreadable template that
  was newly chosen. A slot that already uses an unreadable template may keep it, so the
  rest of the plan stays editable.
- `TrainingPlan.preview` computes what saving would do (`PlanPreview`: created, updated,
  removed, unresolved, and the occurrences kept because the user changed them) without
  writing anything. Saving runs the same computation again against the store as it is
  then; it never applies a stored preview, so a stale preview cannot overwrite newer
  changes.

### Order within a day

`orderInDay` is the canonical order of the occurrences on a day; equal values are
ordered by creation, then by ID (`DayOrderKey`). Times never reorder workouts by
themselves: a plan slot's order is its position in the draft, and
`PlanDraft.sortByTime` orders a day by time only when the user asks. Workouts scheduled
by hand go after the ones already on the day. An occurrence the user moved is
rescheduled (touched), so reconciliation keeps its position.

#### Reordering

Implemented in `DayOrdering` (pure, in `Models/`), `ScheduledWorkout.move(toPosition:)`,
and the reconciler, without schema changes:

1. **Only the moved occurrence becomes rescheduled.** It gets a value between its new
   neighbors; nothing else on the day changes. Cancelled occurrences and occurrences
   with a started or completed session cannot be moved.
2. **Spaced values.** Values are spaced by 1024 (`DayOrdering.spacing`): plan slots
   generate `position × 1024`, workouts added by hand go 1024 after the last one
   (`DayOrdering.after`), a move takes the midpoint of its neighbors, and a move to the
   top or bottom goes 1024 before the first or after the last. Values are `Int` and may
   be negative.
3. **No gap left.** After about ten moves into the same gap, the neighbors' values are
   adjacent. The day is then renumbered (`index × 1024`, in its new displayed order) in
   the same transaction as the move. Renumbering keeps the displayed order and is not a
   user decision about the other occurrences, so it marks none of them rescheduled.
4. **Reconciliation compares relative order, not values.** A plan's untouched
   occurrences on a day match the pattern while they are in the order of their slots,
   whatever their values (`DayOrdering.slotOrders`). When the user reorders the slots in
   the plan editor, reconciliation hands out the values those occurrences already have
   again in the new slot order, so they keep their places relative to other plans'
   workouts and workouts added by hand. New occurrences take a value between their
   neighbors. Time and template updates still reach renumbered neighbors, because they
   stay untouched. `PlanPreview.keptChangedByUser` ignores order for the same reason.
5. **Several plans on one day.** Each plan only orders its own occurrences, so plans
   never fight over a day. Equal values (two plans' first slots) are ordered by
   creation, then ID (`DayOrderKey`), the same on every launch; the first move between
   them renumbers the day and turns the displayed order into explicit values.
6. **Deterministic and persistent.** The order is the stored values plus `DayOrderKey`;
   nothing depends on fetch order, and restarts and reconciliation keep it.

Existing stored values (`0, 1, 2, …`) need no migration: rule 3 renumbers a day the
first time a move needs a gap there. `DayOrderingTests` and `OccurrenceOperationsTests`
cover repeated moves into one gap, moves across two plans' equal values, a restart,
reconciliation after moves, later time and template changes, and a slot reorder in the
editor after manual moves.

### Plan lifecycle

`PlanPhase` tells upcoming, current, and ended plans apart. The UI prefers ending and
archiving over deleting.

| Operation | Effect |
| --- | --- |
| `end(lastDay:)` | Only for a plan in progress that is not archived (`planArchived` otherwise). The last day is between yesterday (or the start day, if later) and the current end, so the period stays valid. Untouched occurrences after it are removed; past ones and the ones the user changed stay (`endingPreview` lists them). |
| `archive` | A plan that has not started or has ended. A plan in progress throws `planInProgress`: it is ended first, so an archived plan's period never reaches past the day it stopped. The period stays as it is (a plan that has not started keeps a valid one), and the plan stops scheduling from today on. Untouched future occurrences are removed; history and the occurrences the user changed stay (`archivingPreview`). Daily reconciliation skips archived plans. |
| `restore` | Schedules an archived plan's workouts again from today on; occurrences that still exist, including the ones the user changed, are kept as they are and not created twice, and days already past are not filled in. |
| `delete` | Permanent: the plan, its entries, and all its occurrences, past ones included. Sessions stay. |

### When reconciliation runs

Besides every pattern change, `TrainingPlan.reconcileActivePlans` reconciles every plan
that is not archived and has not ended, at launch and whenever the current day changes
(see [architecture](architecture.md#the-current-day)). Each plan is reconciled in its
own transaction; a plan that fails is reported and left as it was, and the others are
still reconciled.

### Rest days

An explicit rest day is an occurrence of kind `rest`, from a plan slot or scheduled by
hand. Days with nothing scheduled are simply free. A rest day never removes or replaces
workouts on the same day; `DayKind` reports such a day as training that is also marked as
rest.

## Lifecycles

```mermaid
stateDiagram-v2
    direction LR
    state "ScheduledWorkout" as S {
        [*] --> planned
        planned --> skipped : skip
        skipped --> planned : unskip
        planned --> cancelled : cancel
        planned --> planned : reschedule / customize
    }
```

Skipping, cancelling, rescheduling, and customizing require `planned` and no in-progress
or completed session. Cancelled occurrences stay in the store, so the plan does not bring
them back.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> inProgress : start / startAdHoc
    inProgress --> completed : finish
    inProgress --> cancelled : abandon
```

- At most one session is in progress. Starting the scheduled workout whose session is
  running resumes that session (`SessionStart.resumed`); starting anything else throws
  `SessionError.anotherSessionInProgress`.
- Each attempt is a separate session linked to the same occurrence. After abandoning or
  completing, the workout can be started again.
- A session can finish with exercises not done; they keep their state.
- Every log change is saved at once (`updateLog`). After a restart,
  `WorkoutSession.inProgress(in:)` returns the session to resume.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> pending
    pending --> deferred : defer
    deferred --> pending : resume / log a set
    pending --> completed : complete
    deferred --> completed : complete
    pending --> skipped : skip
    deferred --> skipped : skip
    completed --> pending : reopen
    skipped --> pending : reopen
```

*Deferred* means "come back later" (the equipment is busy); *skipped* means "not in this
session". Sets have stable IDs and can be logged, corrected, cleared, added, and removed
while the session is in progress. Recorded repetitions may be zero; planned ones may not.

### Calendar status

Derived, never stored (`CalendarStatus`). The first matching rule wins:

1. an in-progress session → in progress
2. a completed session → completed
3. planning state cancelled → cancelled
4. planning state skipped → skipped
5. rest day → rest
6. planned, day in the past → missed
7. planned

Abandoned sessions do not count.

### Endurance execution (not implemented yet)

An endurance session currently records only summary values (`elapsedSeconds`,
`distanceMeters`). Resuming it after a restart restores the session, but not the position
within the workout. Phase 5 will add to `SessionLog`, with a new format version:

- the current `ExpandedStepID` and when it started
- per executed step: start, end, and measured values (distance, average heart rate,
  pace or power)
- per-step use of the heart rate zone bounds that Phase 4.2 freezes on the session when
  it starts, so history keeps the values used even after the profile changes

Until then, endurance workouts are not resumable at the step level.

## Dates and time zones

- **Planned days** are civil dates in the Gregorian calendar (`LocalDate`), stored as
  `yyyymmdd` integers and validated on read. They are independent of time zones, so
  travel and daylight saving time cannot move a workout to another day. Day arithmetic is
  integer arithmetic on days since 1970-01-01.
- **Planned times** (`LocalTime`, minutes since midnight) float: 07:00 is 07:00 wherever
  the device is that day. On a daylight saving day, a time that does not exist moves
  forward by the gap (02:30 → 03:30), and a time that occurs twice resolves to the first
  occurrence.
- **Sessions** store instants (`Date`) plus the time zone they started in; their `dayKey`
  is the local day of the start in that zone.
- Formatting uses `FormatStyle` with the user's locale and calendar, separately from how
  dates are stored.
- Calendar integration may later need fixed-time-zone events (for example a class at
  18:00 Berlin time); that would be a separate field, not a change to these semantics.

## Units and validation

| Quantity | Unit |
| --- | --- |
| Duration | seconds (`Double`) |
| Distance | meters |
| Weight | kilograms |
| Pace | seconds per kilometer |
| Power | watts (`Int`) |
| Heart rate target | zone number 1…5 |

Validation (`WorkoutSnapshot.validate()`, `PlanPattern.validate()`) rejects NaN and
infinity, non-positive durations, distances, and paces, inverted ranges, pace outside
running and power outside cycling, content that does not fit the activity, empty names,
duplicate IDs, and values beyond sane bounds (`WorkoutLimits`). `nil` means unknown and is
different from zero: a planned duration of zero is invalid, an unspecified one is not.

## Deleting

| Deleted | Effect |
| --- | --- |
| Template | Entries, occurrences, and sessions keep existing; their `template` becomes `nil`. Occurrences and sessions keep their snapshots and `sourceTemplateID`. Use `WorkoutTemplate.remove`, which archives instead of deleting while an active plan or a future occurrence uses the template. |
| Plan | Its entries and occurrences, past ones included, are deleted. Sessions are kept; their `scheduledWorkout` becomes `nil`. Ending or archiving a plan keeps its history instead (see [Plan lifecycle](#plan-lifecycle)). |
| Plan entry | Its occurrences are kept. Use `TrainingPlan.removeEntry` to also remove untouched future ones. |
| Occurrence | Its sessions are kept. |
| Session | Nothing else changes. Sessions are only deleted explicitly. |

Archived templates stay usable by the plans that reference them. Besides `remove`, the
library archives and restores templates explicitly (`archive`, `restore`); neither
changes the content or its revision.

## Transactions

Every operation runs in `ModelContext.commit`:

1. Changes already pending in the context (for example a field a view edited directly,
   not yet autosaved) are saved first. If that fails, the operation does not run and
   those changes stay pending.
2. The operation runs, then the context is saved. SQLite writes the save in one
   transaction: all of the operation's changes, or none.
3. If the operation throws or the save fails, `rollback()` discards the operation's
   unsaved changes and restores the objects. Nothing half-done stays visible or gets
   saved later by autosave. Because of step 1, unrelated changes are not lost.

Operations do not nest, and run on the context's actor (the main actor for the main
context). Nothing in the persistence layer is `async`, so autosave cannot run in the
middle of an operation.

What the tests cover:

- **Domain failures** (validation errors, invalid transitions, unreadable payloads) are
  thrown inside an operation. Tests check that the store and the in-memory objects are
  unchanged, including a reconciliation that fails after creating some occurrences.
- **Store save failures** are real: a test opens the store file read-only
  (`allowsSave: false`), so SQLite refuses the write. The test checks that the operation
  throws, is rolled back, and the file still holds the old data. Other causes (full disk,
  I/O errors) take the same path but are not simulated.

## Concurrency

The models are `nonisolated` (nested in the `nonisolated` `SchemaV1`) and not
`Sendable`, and so are `ModelContext` and the operations. Swift's region-based isolation
lets a non-`Sendable` object be used only in the isolation domain it belongs to, so the
compiler rejects passing a model or a context to another actor. The app uses only the
main context on the main actor. Background work later goes through a `@ModelActor` with
its own context, receiving `PersistentIdentifier`s, never model objects.

## Store

`KinetfoldStore.makeContainer(at:)` opens the store with the versioned schema and
migration plan, with CloudKit explicitly disabled. Unit tests (the app is their host) and
UI tests (`-KinetfoldInMemoryStore`) use in-memory stores; tests that need a restart use a
file in a temporary directory.

If the store cannot be opened, the app shows `StorageErrorView` instead of crashing and
does not touch the file. **Recovery limitations:** the app has no repair or export path
yet. A temporary cause (full disk) resolves with a restart; a store written by a newer
schema needs the newer app version. Deleting the app deletes the store. Backups are the
system's (iCloud or computer backup of the device).

A `ModelContext` does not keep its `ModelContainer` alive. Keep a reference to the
container for as long as its contexts are used.

## CloudKit readiness

Sync is not enabled (`cloudKitDatabase: .none`). The schema follows CloudKit's
constraints, and a test checks them: defaults or optionals for every attribute, optional
relationships with inverses, no unique constraints, no `.deny` delete rules.

Known limitations to solve when sync is built:

- **Duplicate occurrences.** Two devices reconciling the same plan each create the
  occurrence for (entry, day), with different UUIDs. Sync needs a deduplication step;
  the reconciler already treats the first occurrence of a key as the existing one.
- **One session in progress** is enforced per device, not across devices.
- **JSON payloads conflict as a whole**: concurrent edits of one template or one session
  log on two devices resolve to the last writer, not a merge.
- **Unique IDs are not enforced** by the store. They are random UUIDs, so collisions only
  come from duplicated records, which deduplication handles.
- **Record size.** CloudKit records are limited to about 1 MB; workouts and logs are a
  few kilobytes, but very large ones would need `.externalStorage`.
- **Schema changes** become additive-only once the CloudKit schema is deployed to
  production.
