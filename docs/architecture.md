# Architecture

Kinetfold is a small SwiftUI app that will grow. The architecture aims to stay simple:
use what SwiftUI and SwiftData provide, and add structure only when a concrete need
appears. This document records the decisions and why they were made.

## Overview

```
KinetfoldApp (@main, App lifecycle, opens the ModelContainer)
├── RootView (TabView, tab selection in @SceneStorage)   if the store opened
│   ├── TodayView     ─┐
│   ├── CalendarView   │  one NavigationStack per tab; plans are pushed from it
│   ├── WorkoutsView   │
│   └── HistoryView   ─┘
└── StorageErrorView                                      if it did not
Models/        plain value types with domain logic (dates, workouts, plans, session logs)
Persistence/   SwiftData schema, container, and the operations on the models
```

The domain model, its persistence, and the rules for snapshots, scheduling, and history
are described in [domain-model.md](domain-model.md).

## Repository layout

```
Kinetfold/                  app target (synchronized folder: files are picked up automatically)
  App/                      entry point, root view, tab definitions
  Features/<Feature>/       one folder per feature: its views and, later, its state
  Models/                   domain types and logic, independent of SwiftUI and SwiftData
  Persistence/              SwiftData schema (SchemaV1), container, model operations
  Resources/                asset catalog, String Catalog (Localizable.xcstrings)
KinetfoldTests/             unit tests (Swift Testing)
KinetfoldUITests/           UI tests (XCTest)
docs/                       documentation
scripts/                    helper scripts used by the Makefile and CI
```

Folders are created only when they hold code. `Features/Workouts/Editor/` holds the
editors and the few input components they share. `Features/Shared/` holds presentation
shared across features, such as each activity's icon and color. `Services/` and an app-wide UI
components folder do not exist yet. They will be added together with the first code that needs them
(see the roadmap).

The Xcode project uses **file-system synchronized groups** (Xcode 16+): the `Kinetfold`,
`KinetfoldTests`, and `KinetfoldUITests` folders are mirrored into the project, so adding,
moving, or deleting files does not change `project.pbxproj`. This avoids the most common
source of merge conflicts in Xcode projects.

## Decisions

### Single app target, feature folders

All app code lives in one target, organized by feature. Splitting into Swift packages
(modules) adds build configuration and access-control overhead. That cost is worth paying
once a boundary is real, for example a reusable workout-file parser for Garmin import, but
not before.

### Views own their state, ViewModels only where they help

SwiftUI views are lightweight value descriptions, not long-lived objects like
`UIViewController`. State lives in property wrappers (`@State`, `@SceneStorage`,
`@Environment`, and later `@Query`), and SwiftUI updates the view when it changes.

A separate ViewModel per view (classic MVVM) mostly duplicates what SwiftUI already does.
Kinetfold introduces an `@Observable` class only when a view needs state with non-trivial
behavior. The live workout session is the obvious first candidate: a timer, the current
interval, and skipped exercises that can be revisited.

### Domain logic in plain types

Logic that does not depend on UI, like "which week contains this date", lives in plain
Swift value types under `Models/` (for example, `PlanPattern`). They are trivial to unit
test and are marked `nonisolated` so they are not tied to the main actor (see Concurrency).

### Persistence: SwiftData, directly from views

SwiftData models are read with `@Query` in views and written through the `ModelContext`
from the environment. There is no repository layer: SwiftData already abstracts storage,
and `@Query` keeps views updated automatically. Wrapping it would lose that, with no
clear benefit for a single-store, on-device app.

Operations that involve rules or several objects are methods on the models, in
`Persistence/` (for example `TrainingPlan.addWorkout`, `WorkoutSession.start`). They take
the context and `today`/`now` as parameters, validate, and save atomically through
`ModelContext.commit`. The rules themselves are pure functions on value types in
`Models/` (`OccurrenceReconciler`, `SessionLog`, `CalendarStatus`), tested without a
database.

**Entities and values.** Things with their own identity and lifecycle are SwiftData
entities: templates, plans, plan entries, scheduled workouts, sessions. The structure
inside a workout (steps, repeat blocks, exercises) and a session's log are `Codable`
values stored as versioned JSON. See [domain-model.md](domain-model.md) for the
trade-off and the format rules.

**Schema versioning.** The models live in `SchemaV1: VersionedSchema`, with a
`SchemaMigrationPlan` from the first release. Top-level type aliases point at the current
version. Since the first TestFlight beta (0.1.0), testers keep real data in this schema:
every change must migrate it without loss (see
[releasing.md](releasing.md#schema-and-format-changes)).

**CloudKit readiness.** Models follow CloudKit's constraints from the start, so iCloud
sync can be turned on later without migrating data:

- every stored property is optional or has a default value
- no `@Attribute(.unique)` constraints
- all relationships are optional and have inverses
- schema changes go through `VersionedSchema` and a migration plan

CloudKit is explicitly disabled in the `ModelConfiguration` until sync is built.

**Isolation.** The models are `nonisolated` (they are nested in the `nonisolated`
`SchemaV1`) and not `Sendable`. The compiler keeps each one in the isolation domain of
the context it came from; the app uses the main context.

### Editing with drafts

Editors never bind fields to SwiftData models. An editor copies the template's
definition into a value (`WorkoutDraft`) in `@State`, and nested editors (steps,
exercises) work on their own copies (`StepForm`, `ExerciseForm`), presented as sheets
with Cancel and Done. Because these are value types, a copy cannot share state with the
original: Cancel simply drops it. Only Save validates the whole draft and calls a
template operation, which commits atomically. Comparing the draft with one made from the
original tells whether there are unsaved changes.

- **Identity, not position.** Steps, repeat blocks, and exercises are addressed by their
  stable `id` (`EnduranceWorkout.replaceStep`, `StrengthWorkout.upsertExercise`), so an
  editor that was opened before a reorder still edits the right element, and an element
  that no longer exists is not edited at all. These operations live in
  `Models/WorkoutEditing.swift` and are unit-tested.
- **Number fields hold text.** The forms keep what the user typed and parse it with the
  locale's decimal separator when the editor saves (`NumberInput`). Text that is not a
  number is reported; it never silently falls back to the previous value, and a field
  that still has focus is read like any other.
- **Sheets are presented from the editor root**, not from rows inside the form: rows of a
  `List` or `Form` are created lazily, and a sheet attached to one can disappear with it.
- **Gesture alternatives.** Every reorder or delete gesture is also a context menu item
  and a VoiceOver action (`rowActions`).

The workout library filters and sorts in memory (`LibraryFilter`, `LibrarySortKey`)
rather than in the `@Query`, so locale-aware matching and ordering stay in tested, pure
code. A personal library is small enough for this.

### Dependency injection via the SwiftUI environment

There is no DI framework. Dependencies that views need are passed through the SwiftUI
environment (`@Environment`). Every view that needs "today", for example, reads
`@Environment(\.today)` (see below), so previews and tests can supply a different day.

### The current day

What "today" is decides what Today shows, which workouts are missed, and from which day
plans are reconciled, so the app has exactly one current day. `CurrentDay`, an
`@Observable` object created once in `KinetfoldApp`, holds it; `RootView` puts it into
the environment as `\.today` for every tab.

It changes when the next day begins while the app is in the foreground (a task sleeps
until then), on `UIApplication.significantTimeChangeNotification` (midnight, time zone
and daylight saving changes, clock changes), on a system time zone change, and when the
app becomes active. Whenever it changes, and once at launch, `RootView` reconciles every
active plan (`TrainingPlan.reconcileActivePlans`). A plan that fails is named in an
alert with "Try Again"; the app and the other plans keep working.

`CurrentDay` takes its clock and time zone as closures, the test seam: unit tests move
them by hand across midnight and time zones, and Debug builds accept
`-KinetfoldSimulatedNow <ISO 8601>` so UI tests can start the app a few seconds before
midnight and watch Today change.

### Integrations at the edges, introduced when built

Calendar (EventKit), Apple Health, and Garmin will each get a small service type when
their feature is built. A protocol is introduced only where a test or preview needs a
substitute, for example around a network client. Garmin specifically: the domain model
stays the source of truth, and import/export maps to and from it at the boundary, so no
Garmin type leaks into the app's model. The Garmin design, and what blocks it, is in
[garmin-integration.md](garmin-integration.md).

### Concurrency

The project uses the Swift 6 language mode with complete concurrency checking. The app
target sets two Xcode 26+ build settings:

- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`: every declaration is on the main actor
  unless it opts out. UI code is main-actor code anyway, so this removes most
  annotations and most concurrency errors in an app like this.
- `SWIFT_APPROACHABLE_CONCURRENCY = YES`: enables upcoming features that make async code
  behave more intuitively. Notably, `nonisolated async` functions run on the caller's
  actor instead of hopping to a background thread.

Code that should run off the main actor, such as pure domain logic or later file parsing,
opts out explicitly with `nonisolated`. For a `nonisolated` type, mark its extensions
`nonisolated` too: otherwise their members and protocol conformances (such as `Codable`)
are inferred to be main-actor isolated, and using them from nonisolated code fails to
compile. The test targets do not use main-actor default
isolation, so tests for main-actor types are marked `@MainActor`.

### Localization

All user-facing text goes through `Kinetfold/Resources/Localizable.xcstrings` (String
Catalog). SwiftUI treats string literals in `Text`, `Label`, `navigationTitle`, and so on
as localization keys automatically. Model code uses `LocalizedStringResource`. Dates and
numbers are formatted with `FormatStyle` (`.formatted(...)`), which follows the user's
locale and calendar. Stored days stay Gregorian (`LocalDate`) regardless; only their
display follows the user's settings, and a plan keeps the week start it was created
with, so a region change never shifts an existing pattern.

### Platform and deployment target

iPhone only, iOS 26 and later. iOS 26 is one release behind the current SDK (iOS 27), so
it covers most active devices while providing a mature SwiftData, the `Tab` API, and the
current system design. iPad support can be added later; SwiftUI makes it mostly a layout
question.

## Known limitations

Tracked in the [roadmap backlog](roadmap.md#backlog-and-known-limitations).
