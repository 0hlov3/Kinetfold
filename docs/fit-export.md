# FIT workout export: evaluation

Status: **evaluation for [Phase 4.3](roadmap.md#phase-43-fit-workout-export); no code,
no dependency.** Implementation needs the maintainer's approval of the route chosen
below and a licence check.

Checked on 2026-12-28 against
[Garmin's FIT overview](https://developer.garmin.com/fit/overview/) and the
[FIT Swift SDK repository](https://github.com/garmin/fit-swift-sdk) (README,
`Package.swift`, `LICENSE.txt`, releases). The FIT protocol, workout file type, and
workout encoding pages load their content in the browser and could not be read
automatically; the points marked *unverified* below come from them and must be checked
there before coding.

## Why

FIT workout files put Kinetfold's structured running and cycling workouts on Garmin and
other devices without any Garmin API, account link, or network access. It is the
interim route while the Garmin APIs are blocked (see
[garmin-integration.md](garmin-integration.md)).

## Option A: Garmin's FIT Swift SDK

Facts from the repository:

- Official Swift package (`FITSwiftSDK`), Swift tools 6.0 with language modes 5 and 6,
  iOS 14+. Depends on Apple's `swift-collections`. Released frequently (21.223.0 at the
  time of writing).
- The README's examples show encoding activity files. Encoding workout files is not
  shown and is likely, but unconfirmed.
- Licence: the *FIT Protocol License Agreement* (last updated 12 October 2022), not an
  open-source licence. It grants a "non-exclusive, royalty-free, non-transferable,
  non-sublicensable, limited license … for Licensee's internal business purposes". Its
  section 2(d) forbids distributing the SDK "or any derivatives thereof so that any part
  of it becomes subject to any license that requires that the Licensed Technology … be
  disclosed or distributed in source code form, or that others have the right to modify
  it". Other terms: keep Garmin's notices, follow the FIT protocol, no use in
  safety-critical applications, Kansas law.

Assessment:

- **Licensing: incompatible as far as can be judged without legal advice.** Kinetfold is
  AGPL-3.0, whose recipients get the source and the right to modify it. Bundling the
  SDK in the app, or vendoring it in the repository, conflicts with section 2(d) and with
  "non-sublicensable". The project rules also forbid changing the licence.
- Swift compatibility and maintenance would otherwise be good: official, current, and
  built for Swift 6.
- It would be the project's first third-party dependency (two, with
  `swift-collections`).

Conclusion: **do not use the SDK in the app.** It remains useful as a development tool
outside the repository, for example decoding exported files during manual tests, and
Garmin's FIT tools (such as FitCSVTool from
[fit-sdk-tools](https://github.com/garmin/fit-sdk-tools)) can validate output.

## Option B: a minimal encoder in the app (recommended)

A workout file is small and its structure is fixed, so a workout-only encoder is a
limited amount of code: a plain `nonisolated` type in `Models/` (or `Features/` for the
sharing UI) that turns a `WorkoutSnapshot` into bytes, with no dependency.

To confirm before coding:

- **Licence position.** The SDK licence defines the licensed technology as the SDK,
  including "documentation describing the FIT protocol". Whether writing an independent
  encoder from that documentation is covered, and whether the result can be AGPL, needs
  an answer from Garmin or legal advice. This is the gate for Phase 4.3.
- **Protocol details** (*unverified*, from the FIT protocol page): file header, record
  headers, definition and data messages, byte order, base types, and the file CRC.
- **Workout file contents** (*unverified*, from the workout file type and the workout
  encoding cookbook page): a `file_id` message of type workout, a `workout` message
  (sport, name, number of steps), and one `workout_step` per step, with duration type
  and value, target type and value, intensity, and repeat steps that refer back to an
  earlier step. The field scales (milliseconds, centimetres), and how heart rate zones
  and custom BPM, speed, and power ranges are encoded, come from the SDK's
  `Profile.xlsx`.

Mapping (to verify against the profile):

| Kinetfold | FIT workout step |
| --- | --- |
| `StepPhase` warm-up, active, recovery, rest, cool-down | intensity |
| `StepGoal.time`, `.distance`, `.open` | duration type and value |
| `RepeatBlock` | a repeat step after the block's steps |
| `IntensityTarget.heartRateZone` | heart rate target with a zone (the device's own zones), or a BPM range from the Phase 4.2 profile |
| `.pace` | speed target (pace converted to m/s) |
| `.power` | power target in watts |

Rules:

- Only running and cycling workouts export. Strength and custom activities are not
  offered.
- Values FIT cannot represent are listed before export; nothing is dropped silently.
- Zone targets: export the zone number by default, so the watch uses the zones the user
  set there. Exporting the Phase 4.2 BPM bounds is an option once profiles exist.

Tests: golden files for each step and target type, CRC checks, and a round trip through
FitCSVTool or the SDK during development only (not a test dependency in the
repository).

## Export and device import workflow

In the app: a workout's detail screen offers "Export as FIT File", which writes the
file to a temporary location and opens the system share sheet (save to Files, AirDrop,
and so on). No permission is needed.

Getting the file onto a device: **unverified, to be tested.** iOS cannot write to a
Garmin watch directly. The routes to test are:

1. Copy the file over USB from a computer into the watch's folder for new files or
   workouts (the folder name varies by device; check Garmin's device manual).
2. Import into Garmin Connect, if Garmin Connect accepts workout FIT files (it may only
   accept activities).
3. Third-party apps that transfer workout files.

Record each tested device, firmware, route, and result here before the feature is
described to users.

| Device | Firmware | Route | Result |
| --- | --- | --- | --- |
| — | — | — | not tested yet |
