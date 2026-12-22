# CLAUDE.md

Guidance for AI coding assistants working in this repository.

## Project

Kinetfold: a native iOS training planner (Swift 6, SwiftUI, SwiftData, iOS 26+, iPhone).
Offline-first, no backend, no account, no analytics or telemetry, no third-party
dependencies. Licensed AGPL-3.0; do not change the license.

Read `docs/architecture.md` before structural changes and `docs/roadmap.md` for scope.

## The maintainer

The maintainer is an experienced Go/Kubernetes/platform engineer who is new to Swift and
iOS. Explain Swift-specific concepts and decisions (property wrappers, Observation,
actors and isolation, the SwiftUI lifecycle, SwiftData) briefly, and compare them with Go
when that helps. Prefer idiomatic Swift over patterns from other languages.

## Commands

```sh
make build          # build for the simulator
make release-build  # unsigned Release build for devices (no simulator)
make test           # unit tests (Swift Testing)
make ui-test        # UI tests (XCTest)
make format         # swift format, in place
make lint           # formatting check, as in CI
```

Override the simulator with `DESTINATION='platform=iOS Simulator,name=…,OS=…'`. If
`xcodebuild` reports that the developer directory is a Command Line Tools instance, the
user must run `sudo xcode-select -s /Applications/Xcode.app`.

Before reporting work as done, run `make lint build release-build test` (and
`make ui-test` for UI changes). Read results from `build/Results/*.xcresult` with
`xcrun xcresulttool get test-results summary --path <bundle>`.

## Rules

- Scope: implement only the current roadmap phase. No placeholder services, unused
  folders, or abstractions for future integrations.
- Architecture: views own their state; add an `@Observable` model only for non-trivial
  view logic. No repository layer over SwiftData. No protocols without a second
  implementation or a test that needs one. Pass dependencies through the SwiftUI
  environment.
- Domain logic goes in plain types under `Kinetfold/Models/`, marked `nonisolated` when
  it is pure, with unit tests.
- Concurrency: the app target uses main-actor default isolation and approachable
  concurrency. Do not silence diagnostics with `@unchecked Sendable` or
  `nonisolated(unsafe)` without a comment explaining why.
- Beta testers have real data since 0.1.0. Never change `SchemaV1` or a payload format
  in place: add `SchemaV2` with a migration stage, or a new payload format version that
  still reads the old one, with a test that opens data written by the previous build.
- SwiftData models must stay CloudKit-compatible: optional or defaulted properties, no
  unique constraints, optional relationships.
- Every user-facing string goes in `Kinetfold/Resources/Localizable.xcstrings` with a
  German translation. Use system fonts, colors, and SF Symbols, and support Dynamic Type
  and VoiceOver.
- Files are in synchronized folders: do not edit `project.pbxproj` to add files.
- Tests: Swift Testing for unit tests, XCTest only for UI tests. Use fixed calendars and
  time zones in date tests.
- Do not commit, push, or add dependencies without the maintainer's approval.
