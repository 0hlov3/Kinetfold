# Roadmap

Phases are ordered by dependency, not by date. Each phase ends with a working, tested app.

## Phase 1: Foundation ✅

- Xcode project, Swift 6 with strict concurrency, iOS 26+
- App shell: Today, Plans, Workouts, History tabs with empty states
- English and German String Catalog
- Unit and UI smoke tests, formatting, Makefile, GitHub Actions CI
- Documentation

## Phase 2: Domain model and persistence ✅

The data model and its rules for every later phase, without UI
(see [domain-model.md](domain-model.md)):

- SwiftData schema (`SchemaV1`, migration plan) for templates, plans, plan entries,
  scheduled workouts, and sessions, CloudKit-compatible, CloudKit disabled
- Workout content as versioned JSON value types: endurance steps and repeat blocks,
  strength exercises, general workouts; validation and canonical units
- Scheduling: weekly and multi-week patterns, rest days, idempotent reconciliation,
  rescheduling, customizing, skipping, cancelling
- Snapshots: scheduled workouts copy their template; template changes apply to future
  occurrences only on request; sessions freeze their workout
- Session lifecycle and strength log: any order, defer, skip, per-set records, resume
  after restart
- In-memory stores for tests; an error screen instead of a crash when the store cannot
  be opened

## Phase 3: Workout library and editors ✅

- Workouts tab: templates with search, activity filter, locale-aware ordering,
  duplicate, archive and restore, and safe deletion (archived instead while a plan uses
  the template)
- Editors on drafts for running and cycling (steps, time, distance, and open goals,
  heart rate zones, pace, power, repeat blocks), strength (exercises, sets, repetitions,
  optional weight and rest), and custom activities (unstructured or with exercises)
- Summaries that distinguish exact totals, partial values, open steps, and estimates
- Editing a template changes only the template; unchanged saves keep the revision
- Accessible reordering, English and German, light and dark mode, Dynamic Type
- Debug-only sample workouts for previews and UI tests, in in-memory stores only
- Semantic activity colors (running green, cycling blue, strength orange, custom
  purple) for activity icons, defined once for later screens; see [design](design.md)

## Phase 4: Training plans and scheduling

- UI for weekly and multi-week plans, several workouts per day, rest days, rescheduling,
  and "update template only" versus "also update future workouts"
- The Today view shows the scheduled workouts
- Reconcile plans when the app becomes active on a new day
- Mark workouts in the planner and on Today with their activity icon and color

## Phase 5: Doing a workout

- Track a workout as you do it, resuming it after the app restarts
- Strength: complete exercises in any order, skip an exercise and come back to it later
- Endurance: step-by-step progress in the session log (new format version), so endurance
  workouts can be resumed too
- Record completed workouts in History

## Phase 6: History and progress

- Training history and progress over time

## Backlog and known limitations

Known gaps in what already exists. Fix them in whichever phase touches the area, or when
they start to matter.

- **Today does not refresh across midnight.** `TodayView` updates its date when the app
  becomes active again, but not while it stays in the foreground past midnight.
- **The first weekday comes from the system locale.** The training week starts on Monday
  or Sunday depending on the region. A user setting may be needed once plans exist.
- **VoiceOver has not been verified manually.** The app uses standard controls, custom
  accessibility labels for steps and exercises, and VoiceOver actions for reordering,
  and was checked at the largest Dynamic Type size in screenshots. Nobody has navigated
  it with VoiceOver on a device or in the simulator yet.
- **iOS 26 has not been verified at runtime.** The deployment target is iOS 26.0, but the
  app has only run on iOS 27.3 (locally) and iOS 27.2 (CI). Install an iOS 26 simulator
  runtime and run the tests on it.
- **No final app icon.** The asset catalog has an empty `AppIcon` slot.
- **No planned duration for custom activities with exercises.** `StrengthWorkout` has
  no duration field; adding one needs a new payload format version. Decide before
  adding it.
- **Applying template edits to scheduled workouts has no UI yet.** The editor saves the
  template only (`update`); `updateAndApplyToFutureOccurrences` gets its choice with the
  plan UI in Phase 4.
- **Long text at the largest accessibility sizes.** Single-line fields (workout and
  exercise names) and picker values truncate, as in system apps; the full text is
  visible while editing.
- **The String Catalog is maintained by hand outside Xcode.** `xcodebuild` does not add
  new keys to it. `LocalizationTests` checks that every key has a German translation,
  but not that every string in the code is in the catalog; building in Xcode syncs it.
- **Endurance sessions are not resumable at the step level.** Only summary values are
  recorded until Phase 5 adds step progress.
- **Unreadable store has no recovery path.** The app shows an error and leaves the file
  alone; there is no repair or export yet.
- **No heart rate zone profiles.** Targets store zone numbers; per-activity profiles, and
  storing the resolved values with each session, come with workout execution.

## Ideas

Candidates for later phases, not yet scheduled.

- **Time-based strength exercises**, such as planks and wall sits: a hold duration per
  set instead of repetitions. Today the sample plank uses one repetition and a note.
  Needs a new payload format version.
- **Optional planned duration for structured strength workouts** (strength workouts and
  custom activities with exercises), so the planner can show how long they take. Needs
  a new payload format version; see the backlog entry above.
- **German training terminology.** Review terms such as "Schritte", "Belastung", and
  "Offen" with German-speaking athletes and prefer the words they use.

## Before the first production release

- **Correcting a finished workout.** Session logs are frozen once a session ends. Add an
  explicit correction of the recorded values (repetitions, weights, exercise states,
  summary). A correction changes only the log, never the session's frozen workout
  snapshot, and keeps the corrected session recognizable as corrected.

## Later

- Calendar integration (EventKit)
- Apple Health
- iCloud sync (CloudKit)
- Garmin Connect
- Workout import and export
- iPad layout
