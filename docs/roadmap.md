# Roadmap

Phases are ordered by dependency, not by date. Each phase ends with a working, tested app.

## Phase 1: Foundation ✅

- Xcode project, Swift 6 with strict concurrency, iOS 26+
- App shell: Today, Plans, Workouts, History tabs with empty states
- English and German String Catalog
- Unit and UI smoke tests, formatting, Makefile, GitHub Actions CI
- Documentation

## Phase 2: Domain model and persistence

- SwiftData schema for activities, workout templates, and their parts (phases, intervals,
  exercises, sets), designed to be CloudKit-compatible
- `VersionedSchema` from the first release
- In-memory containers for previews and tests

## Phase 3: Workout templates

- Create and edit reusable workouts: running and cycling (time- and distance-based
  intervals, heart-rate zones, warm-up, recovery, cooldown), strength (exercises, sets,
  repetitions, weights), and custom activities (e.g. BodyPump, archery)

## Phase 4: Training plans and scheduling

- Weekly and multi-week plans, several workouts per day, rest days
- The Today view shows the scheduled workouts

## Phase 5: Doing a workout

- Track a workout as you do it
- Strength: complete exercises in any order, skip an exercise and come back to it later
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

## Later

- Calendar integration (EventKit)
- Apple Health
- iCloud sync (CloudKit)
- Garmin Connect
- Workout import and export
- iPad layout
