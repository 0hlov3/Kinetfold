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

## Phase 3: Workout templates

- Create and edit reusable workouts: running and cycling (time- and distance-based
  intervals, heart-rate zones, warm-up, recovery, cooldown), strength (exercises, sets,
  repetitions, weights), and custom activities (e.g. BodyPump, archery)

## Phase 4: Training plans and scheduling

- UI for weekly and multi-week plans, several workouts per day, rest days, rescheduling,
  and "update template only" versus "also update future workouts"
- The Today view shows the scheduled workouts
- Reconcile plans when the app becomes active on a new day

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
- **VoiceOver has not been verified manually.** The app uses standard controls, which
  provide labels, and was checked at the largest Dynamic Type size. Nobody has navigated
  it with VoiceOver yet.
- **iOS 26 has not been verified at runtime.** The deployment target is iOS 26.0, but the
  app has only run on iOS 27.3 (locally) and iOS 27.2 (CI). Install an iOS 26 simulator
  runtime and run the tests on it.
- **No final app icon.** The asset catalog has an empty `AppIcon` slot.
- **No preview data yet.** Previews will need an in-memory container with sample data;
  add it with the first view that queries the store (Phase 3).
- **Endurance sessions are not resumable at the step level.** Only summary values are
  recorded until Phase 5 adds step progress.
- **Unreadable store has no recovery path.** The app shows an error and leaves the file
  alone; there is no repair or export yet.
- **No heart rate zone profiles.** Targets store zone numbers; per-activity profiles, and
  storing the resolved values with each session, come with workout execution.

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
