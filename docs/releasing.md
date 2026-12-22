# Releasing

How Kinetfold is versioned and how a build reaches TestFlight. The first release is the
internal beta v0.1.0-beta.1. Nothing here is automated: archiving, signing, and uploading
happen in Xcode on the maintainer's Mac, and CI never signs or uploads anything.

## Versions

| What | Where | Example |
| --- | --- | --- |
| Version (`CFBundleShortVersionString`) | `MARKETING_VERSION` | `0.1.0` |
| Build number (`CFBundleVersion`) | `CURRENT_PROJECT_VERSION` | `1` |
| Git tag | `git tag` on `main` | `v0.1.0-beta.1` |

- The version has three numbers and nothing else: App Store Connect rejects suffixes
  such as `-beta.1`. The beta stage lives only in the Git tag.
- Every upload needs a build number that App Store Connect has not seen for that
  version. Increase it by one for each upload, even if the previous one was rejected or
  never tested. `0.1.0 (1)` is the first; a fixed beta is `0.1.0 (2)`, tagged
  `v0.1.0-beta.2`.
- Raise the version for a new phase or a release to external testers
  (`0.2.0`), and reset the build number to `1`.
- The tag points at the commit the uploaded archive was built from. Tag after the
  upload has been accepted, not before.
- Change both settings in Xcode (target **Kinetfold** → **General** → **Identity**) or in
  `project.pbxproj`, for the app and both test targets, in Debug and Release. Commit
  that change on its own (`chore(release): 0.1.0 (2)`).

## What a Release build contains

- **No test or demo code.** Sample workouts, the sample schedule, the simulated clock,
  and the switch that turns off animations are compiled only in Debug (`#if DEBUG`).
  The in-memory store for tests is chosen only in Debug too: a Release build always
  opens the user's store, whatever its launch arguments. `make release-build` builds
  the Release configuration in CI, so code that only compiles in Debug fails there.
- **Privacy manifest:** `Kinetfold/Resources/PrivacyInfo.xcprivacy` declares no
  tracking, no tracking domains, no collected data, and no required-reason APIs. The
  app's own code calls none of the APIs Apple lists (`UserDefaults`, file timestamps,
  system boot time, disk space, active keyboards); `@SceneStorage` and SwiftData use
  them inside Apple's frameworks, which have their own manifests. Update the manifest
  when the app's code starts using one of them, and when the app starts collecting
  data.
- **Permissions:** none. The app asks for no access (no Health, Calendar, location,
  notifications, camera, or network permission), so `Info.plist` has no usage
  descriptions. Phase 4.1 (Calendar) will be the first to add one.
- **Export compliance:** the app uses no encryption of its own and talks to no server.
  `ITSAppUsesNonExemptEncryption` is `NO`, so App Store Connect does not ask the
  question on each upload. Revisit it if the app ever adds networking with its own
  encryption, or encryption beyond what iOS provides.
- **Signing:** automatic signing with the maintainer's team. The team ID
  (`DEVELOPMENT_TEAM`) is set locally in Xcode and never committed; the committed
  project has it empty. Certificates and provisioning profiles stay in the keychain and
  in Xcode, never in the repository.
- **Bundle identifier:** `aero.schoenwald.kinetfold`. It cannot change once the app is
  in App Store Connect.
- **Devices:** iPhone only, iOS 26.0 and later.

## Data on a tester's device

- The store is a SwiftData file in the app's Application Support folder, inside the
  app's container. A fresh installation creates an empty store on first launch.
- Installing a TestFlight build over a development build installed from Xcode (same
  bundle identifier, same team) keeps the container and its data. Deleting the app
  deletes the store; there is no backup or export yet.
- The schema is `SchemaV1` and has not changed since Phase 2, so every development
  installation opens with the beta unchanged. The first schema change (Phase 4.1) adds
  `SchemaV2` with a migration stage; test updating a beta installation before
  uploading that build.
- A store the app cannot open (damaged, or written by a newer schema) shows an error
  and is left as it is. Going back to an older build after a schema change therefore
  shows that error instead of losing data.
- The store is not synced. CloudKit is explicitly disabled.

## Schema and format changes

From 0.1.0 (1) on, testers keep real plans and workouts in their stores, and an update
must never lose them. Deleting and reinstalling the app is not an acceptable upgrade
path.

- **Never edit `SchemaV1` in place.** Any change to a stored property, entity, or
  relationship adds `SchemaV2` with copies of the changed models and a stage in
  `KinetfoldMigrationPlan` (lightweight where SwiftData can infer it, custom
  otherwise). The first such change is planned for Phase 4.1 (`reservedMinutes`).
- **Never change a payload format in place.** A JSON payload change that an older
  reader could not understand bumps the format version, and the new code still reads
  every older version (see [domain-model.md](domain-model.md)).
- **Test the upgrade.** A schema or format change comes with a unit test that opens a
  store or payload written in the previous format and checks the migrated data.
  Before uploading the build, install the previous TestFlight build on a device, add
  data, and install the new build over it (see the acceptance checklist).
- **No downgrades.** A build that cannot open a newer store shows an error and leaves
  the file alone. Tell testers not to go back to an older build after a schema change.
- **No silent resets.** The app never deletes or replaces a store it cannot open.

## Before archiving

1. `main` is up to date, CI passed on it, and the working tree has no changes except
   the local `DEVELOPMENT_TEAM`.
2. The version and build number are set (see above).
3. Run the checks:

   ```sh
   make lint build release-build test ui-test
   git diff --check
   ```

4. The testing notes for this build are written (`docs/testflight/`).
5. The [manual acceptance checklist](testflight/acceptance-checklist.md) has been
   worked through on a real device with a Release build of the commit to archive. The
   update check is repeated with the TestFlight build before testers get it.

## Archive, validate, and upload

Prerequisites, once: the app record exists in App Store Connect (**Apps** → **+** →
**New App**, platform iOS, bundle ID `aero.schoenwald.kinetfold`, the name, primary
language English, a SKU such as `kinetfold`), and the Apple account in Xcode
(**Settings** → **Accounts**) belongs to the team with the App Manager or Admin role.

1. **Archive.** Open `Kinetfold.xcodeproj`. In the toolbar choose the scheme
   **Kinetfold** and the destination **Any iOS Device (arm64)**. Choose
   **Product** → **Archive**. Archive always uses the Release configuration. The
   Organizer opens when it is done.
2. **Check the archive.** In the Organizer, select the archive and check its version
   and build (`0.1.0 (1)`). The archive's icon must be the Kinetfold icon.
3. **Validate.** Click **Validate App**. Keep automatic signing and symbol upload on.
   If Xcode offers to manage the version and build number, turn that off: the project
   sets them. Validation signs a copy and checks it against App Store Connect without
   uploading it. Fix every error before uploading.
4. **Upload.** Click **Distribute App** → **TestFlight Internal Only** →
   **Distribute**. Xcode signs the app with an Apple Distribution certificate, creating
   it if needed, and uploads it. The build can then only go to internal testers; for
   external testers later, choose **App Store Connect** instead.
5. **Wait for processing.** App Store Connect emails when the build has been
   processed (usually 5–30 minutes). In **TestFlight**, the build appears under
   **iOS Builds**.
6. **Release to internal testers.** Create an internal group (for example
   "Internal"), add testers from the team, add the build to the group, and paste the
   testing notes into **Test Details** → **What to Test** for each language. Internal
   testing needs no Beta App Review.
7. **Tag.** Once the build has been accepted:

   ```sh
   git tag -a v0.1.0-beta.1 -m "Kinetfold 0.1.0 (1), first internal TestFlight beta"
   git push origin v0.1.0-beta.1
   ```

## External testers (later)

External groups need Beta App Review, a beta app description, a feedback email, a
privacy policy URL, and the App Privacy answers in App Store Connect (Kinetfold
collects no data: "Data Not Collected"). Prepare those before the first external
build.
