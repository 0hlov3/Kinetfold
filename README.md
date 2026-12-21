# Kinetfold

**Your training. Your rules.**

Kinetfold is an open-source, native iOS app for creating, scheduling, and tracking your own
training plans. It is for athletes who combine endurance sports, strength training, and other
activities without following a predefined coaching program.

> **Status:** early development (Phase 4, training planner). You can build a library of
> running, cycling, strength, and custom workouts, plan them in weekly or multi-week
> training plans or on single days, and see them in Today and a week and month
> calendar. Workout tracking comes next. See the [roadmap](docs/roadmap.md).

## Principles

- **Native:** Swift, SwiftUI, and SwiftData, following Apple's Human Interface Guidelines.
- **Offline-first and private:** your data stays on your device. No account, backend,
  analytics, ads, or telemetry.
- **No third-party dependencies** unless there is a strong, documented reason.
- **Localizable:** English and German from the start.

## Planned features

- Weekly and multi-week training plans, with several workouts per day and rest days
- Reusable workout templates
- Running and cycling workouts with heart-rate zones, distance- and time-based intervals,
  and warm-up, recovery, and cooldown phases
- Strength training with exercises, sets, repetitions, and weights, done in any order,
  with exercises you can skip and come back to later
- Custom activities such as BodyPump or archery
- Calendar integration, training history, and progress tracking
- Later: Apple Health, iCloud sync, Garmin Connect, and workout import/export

## Getting started

Requirements: macOS with Xcode 27.3 or later and an iOS Simulator runtime. The app targets
iOS 26 and later.

```sh
make build      # build for the simulator
make test       # unit tests
make ui-test    # UI smoke test
make lint       # check formatting
```

Or open `Kinetfold.xcodeproj` in Xcode and run the `Kinetfold` scheme.

See [docs/development.md](docs/development.md) for setup, commands, and conventions.

## Documentation

- [Architecture](docs/architecture.md): structure, patterns, and decisions
- [Development](docs/development.md): toolchain, commands, testing, and CI
- [Design](docs/design.md): visual conventions, colors, accessibility, and localization
- [Roadmap](docs/roadmap.md): phases and planned features

## License

Kinetfold is licensed under the [GNU Affero General Public License v3.0](LICENSE).
