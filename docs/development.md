# Development

## Prerequisites

- A Mac that runs Xcode 27.3 (developed on macOS 27.3)
- **Xcode 27.3** (build 27C47); Swift 6.4 ships with it
- An iOS Simulator runtime (the app targets iOS 26.0+; development uses iOS 27.3)
- `make` and `jq` (both in `/usr/bin` on current macOS)

Point the command-line tools at Xcode, not at the standalone Command Line Tools:

```sh
sudo xcode-select -s /Applications/Xcode.app
xcodebuild -version
```

Install a simulator runtime if `xcrun simctl list runtimes` shows no iOS runtime:

```sh
xcodebuild -downloadPlatform iOS
```

No Apple Developer account or signing team is needed for simulator builds. To run on a
physical device, select your team under *Signing & Capabilities* in Xcode, and do not
commit that change.

## Commands

| Command | What it does |
| --- | --- |
| `make build` | Build the app for the simulator |
| `make release-build` | Build the Release configuration for devices, unsigned |
| `make test` | Run the unit tests (`KinetfoldTests`) |
| `make ui-test` | Run the UI tests (`KinetfoldUITests`) |
| `make test-all` | Run both |
| `make format` | Format all Swift files in place |
| `make lint` | Check formatting; fails on any finding |
| `make destination` | Print the simulator that will be used |
| `make clean` | Delete `build/` |

By default, the commands use an iPhone on the newest installed iOS runtime
(`scripts/simulator-destination.sh`). Override it with `DESTINATION`:

```sh
make test DESTINATION='platform=iOS Simulator,name=iPhone 17,OS=27.3'
```

`make release-build` compiles the Release configuration for any iOS device
(`generic/platform=iOS`) with `CODE_SIGNING_ALLOWED=NO`, in its own derived data
(`build/ReleaseData`). It needs no simulator, signing certificate, or Apple account, and
catches code that only compiles in Debug, such as a preview that uses the Debug-only
sample data. Wrap such previews in `#if DEBUG`. Run it before a pull request; it does not
replace archiving and validating a signed build for TestFlight (see
[releasing.md](releasing.md)).

Build products and test results go to `build/` (git-ignored), not to Xcode's global
DerivedData. Result bundles are in `build/Results/*.xcresult`; open them in Xcode, or
summarize one with:

```sh
xcrun xcresulttool get test-results summary --path build/Results/UnitTests.xcresult
```

All commands use the shared `Kinetfold` scheme
(`Kinetfold.xcodeproj/xcshareddata/xcschemes`), the same scheme as in Xcode and CI.

## Project conventions

- **Adding files:** create them in the right folder, on disk or in Xcode. The folders are
  synchronized with the project, so there is no need to add files to the project manually.
- **Formatting:** `swift format` (bundled with the Swift toolchain), configured in
  `.swift-format`: 4-space indentation, 100-column lines, otherwise the defaults. Run
  `make format` before committing. CI runs `make lint`.
- **Localization:** every user-facing string must be in `Localizable.xcstrings` with a
  German translation. Xcode adds new keys to the catalog when you build in the IDE. Fill
  in the German value there. Mark strings that must not be translated with
  `Text(verbatim:)`.
- **Accessibility:** use system fonts and colors, standard controls, and SF Symbols. Check
  new screens at a large Dynamic Type size and with VoiceOver.
- **Language:** English for code, comments, documentation, and commit messages.

## Testing

- **Unit tests** use [Swift Testing](https://developer.apple.com/documentation/testing)
  (`import Testing`, `@Test`, `#expect`, `#require`). Test domain logic in `Models/`
  directly. Pass fixed calendars, time zones, and dates instead of relying on the
  machine's settings.
- **UI tests** use XCTest (`XCUIApplication`), because Swift Testing does not support UI
  automation. Keep them as smoke tests of critical flows. Launch with
  `-AppleLanguages (en)` so labels match.
- Unit tests run inside the app (the app is the test host), so they can use
  `@testable import Kinetfold`.
- **Persistence tests** create their own store with `TestStore` (in memory, one per
  test). Tests of restarts use a store file in a temporary directory
  (`withTemporaryDirectory`). Keep a reference to the `ModelContainer`: a `ModelContext`
  does not keep its container alive, and using it afterwards crashes.
- **Tests never touch the app's real store.** The app detects the test host and opens an
  in-memory store; UI tests pass `-KinetfoldInMemoryStore`.
- **UI tests with data** pass `-KinetfoldSampleData` together with
  `-KinetfoldInMemoryStore` (Debug builds only; ignored for any other store). Find
  elements by accessibility identifier where a label is localized.
- **Accessibility audit:** `AccessibilityAuditUITests` runs Xcode's
  `performAccessibilityAudit` on the calendar and plan screens for missing labels, small
  hit regions, and wrong traits. Contrast and Dynamic Type audits are left out, because
  they flag the system styles the design uses on purpose; check those in screenshots at
  the largest text size. The audit does not replace trying a screen with VoiceOver.
- **Simulated dates:** `-KinetfoldSimulatedNow <ISO 8601>` (Debug only) starts the app's
  clock at that instant; plan and calendar UI tests use it with `TZ=Europe/Berlin` so
  their dates are fixed.
- **Screenshots** for review: `ScreenshotTests` is skipped unless the test runner gets
  `TEST_RUNNER_KINETFOLD_SCREENSHOTS=1`; `TEST_RUNNER_KINETFOLD_LANGUAGE=de`,
  `TEST_RUNNER_KINETFOLD_APPEARANCE=dark`, and
  `TEST_RUNNER_KINETFOLD_CONTENT_SIZE=UICTContentSizeCategoryAccessibilityXXXL` select
  variants. Export the images with
  `xcrun xcresulttool export attachments --path <bundle> --output-path <dir>`.
  Reduced copies of representative screens are in `docs/screenshots/`; replace them
  when a screen changes visibly.
- **Stored JSON fixtures** in `PayloadCodingTests` are a compatibility contract. Add new
  fixtures when the format changes; never edit existing ones.

## Continuous integration

`.github/workflows/ci.yml` runs on every push to `main` and on every pull request:
toolchain info, simulator selection, `make lint`, `make build`, `make release-build`,
`make test`, and `make ui-test`. It boots the simulator during the two builds and waits
for it to finish booting before the tests run, because a cold simulator can make the UI test's app
launch time out. If tests fail,
it uploads the result bundles as an artifact.

| | Local | CI |
| --- | --- | --- |
| Runner image | n/a | `xcode-27` (macOS 27.0.1, arm64) |
| Xcode | 27.3 (27C47) | 27.3 (27C47), selected via `DEVELOPER_DIR` |
| iOS SDK | 27.3 | 27.3 |
| Simulator runtime | iOS 27.3 | newest installed: iOS 27.2 |

Notes:

- `macos-latest` currently resolves to the macOS 26 image, which has only Xcode 26 and
  cannot build with the iOS 27 SDK. The `xcode-27` label is GitHub's dedicated Xcode 27
  image. Its default Xcode is 27.1, so the workflow selects 27.3 explicitly.
- The runner image documents no iOS 27.3 simulator runtime, so CI tests on the newest one
  available (27.2). The app targets iOS 26, so this is still a supported OS.
- On the image, Xcode 27.3 is installed as `Xcode_27.3_Release_Candidate.app`, with
  `Xcode_27.3.app` as a symlink. Its build, 27C47, matches the local release.
- Source: [runner image documentation](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md).
  Check it when you upgrade Xcode.
- The workflow has read-only `contents` permission, pins actions to commit SHAs, and needs
  no secrets: simulator builds are signed ad hoc.
