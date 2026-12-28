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

Delivered in two pull requests, each reviewed on its own.

**Planner foundation and Today** (pull request 1):

- Plan drafts saved in one transaction, with stable entry and occurrence identities;
  previews computed by the same code as the save
- Ending, archiving, restoring, and deleting plans, keeping history and the occurrences
  the user changed
- Reconciliation that reports occurrences it cannot generate (unreadable templates)
  instead of failing or overwriting stored snapshots
- One current day for the whole app, refreshed at midnight, on time zone changes, and
  when the app becomes active; plans are reconciled at launch and on every new day
- The Today tab: today's workouts in their planned order, rest days, an empty state with
  the next workout, and a read-only detail screen

**Training planner and calendar** (pull request 2):

- Calendar tab (renamed from Plans): week and month views, navigation, locale-aware
  weekday order, the month view on `UICalendarView`
- Plan list and editor for weekly and multi-week plans, several workouts per day, rest
  days, and a preview before saving
- One-off workouts; rescheduling, reordering, replacing, customizing, skipping, and
  cancelling individual occurrences; reordering marks only the moved workout as
  changed (see [order within a day](domain-model.md#order-within-a-day))
- "Update template only" versus "also update future workouts", with the number of
  scheduled workouts each choice affects
- Activity icons and colors and status indicators in the planner
- An unsigned Release build in CI (`make release-build`), and the app icon in its Any,
  Dark, and Tinted appearances

## Next: first internal TestFlight beta (v0.1.0-beta.1)

After Phase 4 is merged: the first signed archive, uploaded to TestFlight for internal
testing. Signing uses the maintainer's local team; it is never committed.

## Phase 4.1: Calendar reservations and Apple Calendar

Starts after Phase 4 has been reviewed.

- An optional reserved duration (`reservedMinutes`) on plan entries and scheduled
  workouts: calendar time to block, shown apart from the workout's calculated duration.
  The first schema migration (`SchemaV2`).
- Optional export to Apple Calendar (EventKit), only after the user turns it on:
  single workouts through the system's event editor (no calendar permission needed), and
  keeping future workouts in a calendar the user picks (full access). Kinetfold stays
  the source of truth; it never deletes calendars or touches events it did not create,
  and does not recreate events the user deleted. Links between workouts and events are
  device-local and are never synced.

Delivered in two pull requests, each reviewed on its own:

1. **Reserved durations:** `reservedMinutes` and the `SchemaV2` migration; plan editor,
   scheduling, and occurrence editing. A reservation changed on one occurrence is an
   override that plan changes keep.
2. **Apple Calendar:** controls in a sheet opened from the Calendar tab; automatic
   export covers a rolling window of eight weeks. Event links, and the record of events
   the user deleted (so they are not recreated), are stored in a device-local file in
   the app's storage, outside SwiftData.

## Phase 4.2: Heart rate zones

Local zone profiles, entered by hand. No network access and no Garmin code; the model
leaves room for imported profiles later (see
[garmin-integration.md](garmin-integration.md#heart-rate-zone-profiles)).

- A general profile and optional running and cycling profiles: five zones with BPM
  bounds, validated (increasing, contiguous, within sane limits). A profile records its
  source (manual for now) and when it last changed.
- Deterministic resolution: the activity's own profile, else the general one, else
  none. Strength and custom activities use the general profile.
- Templates and scheduled workouts keep referencing zones by number (the payload format
  does not change); screens show the BPM range of the resolved profile next to the zone.
- Sessions freeze the resolved bounds when they start, so history keeps the values that
  were in effect after the profile changes.
- A place to edit the profiles; where it lives is decided with the phase (there is no
  settings screen yet).
- The second schema migration (`SchemaV3`), after Phase 4.1's `SchemaV2`, with a test
  that opens a store written by the previous version.

## Phase 4.3: FIT workout export

Export structured running and cycling workouts as FIT workout files, shared through the
system share sheet, so they can reach Garmin and other devices without any API.

- **Gated on a licence decision.** Garmin's FIT SDK licence forbids distributing the SDK
  under a licence that requires source disclosure, which rules out bundling it in this
  AGPL-3.0 app. The intended route is a small encoder written in the app from the
  public protocol documentation, once its licence position is confirmed. See
  [fit-export.md](fit-export.md).
- Steps, repeat blocks, time, distance, and open goals, and heart rate zone, pace, and
  power targets map to FIT workout steps; anything FIT cannot express is reported
  before export instead of dropped silently.
- Validated with the FIT SDK's tools during development and on real devices before
  release; the tested devices and the import route are recorded in
  [fit-export.md](fit-export.md).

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

- **The first weekday comes from the system locale.** New plans default to the region's
  week start, and the calendar's weeks follow the region; each plan stores its own, so
  existing plans never shift. A user setting for the calendar's display may still be
  needed.
- **The month view's markers are not read by VoiceOver.** `UICalendarView` does not
  expose decorations to accessibility. Choosing a day announces what is planned, and
  the week view and the selected day's list carry the same information as text.
- **Unschedulable workouts are reported, not repaired.** A plan whose template cannot be
  read shows which workouts it cannot schedule; the user picks another workout or
  updates the app. There is no notification outside the plan's screens.
- **VoiceOver has not been verified manually.** The app uses standard controls, custom
  accessibility labels for steps and exercises, VoiceOver actions for reordering and for
  the calendar's row actions, and announces the selected day in the month view. It was
  checked at the largest Dynamic Type size in screenshots, and Xcode's accessibility
  audit runs on the planner screens in the UI tests. Nobody has navigated it with
  VoiceOver on a device or in the simulator yet.
- **The automated accessibility audit is narrow.** `AccessibilityAuditUITests` checks
  element descriptions, hit regions, and traits on the calendar and plan screens only.
  It leaves out contrast and Dynamic Type (they flag system styles used on purpose and
  `UICalendarView`'s fixed-size day numbers), and it does not cover Today, the workout
  library, or the editors. Those are checked in screenshots; none of it replaces
  VoiceOver testing.
- **A plan cannot end before its first day has passed.** The earliest last day is the
  start day, so a plan ended on its first day stays current until the next day, and
  only then can it be archived. A plan that has not started yet can be archived or
  deleted directly.
- **Cancelled workouts have no list of their own.** The calendar hides them unless
  "Show Cancelled Workouts" is on; cancelling stays final in Phase 4.
- **No signed archive has been validated.** CI builds an unsigned Release build, and a
  local unsigned archive contained all icon variants, but signing, App Store validation,
  and TestFlight come with the first beta.
- **iOS 26 has not been verified at runtime.** The deployment target is iOS 26.0, but the
  app has only run on iOS 27.3 (locally) and iOS 27.2 (CI). Install an iOS 26 simulator
  runtime and run the tests on it.
- **No planned duration for custom activities with exercises.** `StrengthWorkout` has
  no duration field; adding one needs a new payload format version. Decide before
  adding it.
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
- **No heart rate zone profiles.** Targets store zone numbers; profiles, and storing the
  resolved values with each session, come in Phase 4.2.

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

Each integration is optional. The local schedule never depends on any of them, on an
account, or on network access. Nothing for them is built before their milestone: no
provider abstractions, network services, or backend.

- **FIT files:** import FIT activities as sessions (export is Phase 4.3).
- **Garmin Connect:** send workouts through the official Garmin Connect Training API,
  then import Garmin activities and match them to scheduled workouts and sessions.
  Garmin types stay at the boundary; Kinetfold's model remains the source of truth.
  Blocked on Garmin's terms and API access; the design and blockers are in
  [garmin-integration.md](garmin-integration.md).
- **Apple Health:** write completed workouts; read activities to match them to
  scheduled workouts.
- **iCloud sync (CloudKit):** optional; needs occurrence deduplication and keeps
  device-local data, such as calendar links, out of sync (see
  [domain-model.md](domain-model.md#cloudkit-readiness)).
- iPad layout
