# Garmin Connect integration: design and blockers

Status: **design only, blocked.** No code for this integration exists. It stays
in the roadmap's [Later](roadmap.md#later) section until the blockers below are
resolved. The [roadmap rule](roadmap.md#later) still applies: no provider abstractions,
network services, or credentials code before the integration's milestone.

This document records what was checked against Garmin's official documentation on
2026-12-28, what blocks an implementation, and the design to follow once the blockers
are gone. Nothing here has been verified against a live Garmin API.

## Findings from the official documentation

Sources:

- [Personal API](https://developer.garmin.com/gc-developer-program/personal/personal-api/)
- [Personal API FAQ](https://developer.garmin.com/gc-developer-program/personal/personal-faq/)
- [Personal API Swagger docs](https://developer.garmin.com/gc-developer-program/personal/swagger-docs/)
- [Training API](https://developer.garmin.com/gc-developer-program/enterprise/training-api/)

### Personal API

What is documented:

- A user creates a **personal API key** in Garmin Connect
  (`connect.garmin.com/app/settings/personalApiToken`), accepts its terms, and picks an
  expiry of 30, 90, or 180 days or one year. The key is shown once. Garmin emails the
  user about a week before it expires, and deleting the key invalidates its tokens.
- The key cannot call the API directly. It is exchanged for an OAuth 2 access token:
  `POST https://personal.connectapi.garmin.com/personalapitoken-service/personal-api/personal-api-key/token`
  with the header `Authorization: ApiKey <key>`.
- An access token is valid for 24 hours or until the key expires, whichever comes
  first. There are no refresh tokens: a new token is requested with the key again.
- Rate limits exist and may change. Clients must handle rate-limit responses.

What is **not** documented in a form we could read:

- The token response's field names (token, expiry).
- Rate-limit numbers, response status codes, and headers such as `Retry-After`.
- Endpoint paths and response schemas. The Swagger page renders in the browser and its
  content could not be read. `GET /biometric-service/heartRateZones/v2` (from the
  original request) is therefore **unconfirmed**, as is its base URL and whether it
  returns sport-specific profiles.
- Which activity endpoints exist and which fields they return. The FAQ says only that
  the API provides "a selection of commonly used data attributes" and that some
  activities are not included.

Licensing: the FAQ says the Personal API is **for personal, non-commercial use** and is
"not intended for commercial applications serving multiple end users". The linked
Terms of Use and the Supplemental Terms for Personal API Access were not reviewed.

### Training API

- A business program: access is requested through Garmin's developer access form and
  approved by Garmin. Some features need Enterprise access.
- It publishes workouts and training plans to the Garmin Connect calendar after the
  user consents.
- The public page does not document authentication, endpoints, payload schemas, rate
  limits, or errors. They become available only with program access.

## Blockers

| # | Blocker | Resolved by |
| --- | --- | --- |
| B1 | Personal API terms appear to exclude an app distributed to other users (TestFlight, App Store). | Reading the Terms of Use and Supplemental Terms; asking Garmin whether a user-supplied personal key in a free, open-source app is allowed. Until then, nothing based on the Personal API ships. |
| B2 | Endpoint paths and response schemas are unreadable (Swagger page), including heart rate zones and activities. | Reading the Swagger spec in a browser, or the OpenAPI file behind it, and keeping a copy of the spec's version with the code. |
| B3 | Token response fields, error codes, and rate-limit signalling are undocumented. | The Swagger spec (B2), then a manual test with a real key (see [manual validation](#manual-validation)). |
| B4 | Training API needs an approved business application; its schemas are private. | Applying to the Garmin Connect Developer Program. Kinetfold has no company or backend, which may not fit the program. |
| B5 | The Training API most likely uses a server-side OAuth flow with a consumer secret, which an app without a backend cannot keep secret. | The program documentation after approval. If a secret is required, the integration needs a backend, which conflicts with the project's no-backend rule and needs a separate decision. |
| B6 | Networking changes the app's privacy and App Store declarations (privacy manifest, App Privacy labels, export compliance note in [releasing.md](releasing.md)). | Updating those when the first network code is written. |

## What can be built without Garmin

These parts are useful on their own and need no Garmin access. Each is a roadmap phase
of its own, not Garmin groundwork:

1. **Heart rate zone profiles**: [Phase 4.2](roadmap.md#phase-42-heart-rate-zones),
   designed [below](#heart-rate-zone-profiles).
2. **FIT workout export**: [Phase 4.3](roadmap.md#phase-43-fit-workout-export),
   evaluated in [fit-export.md](fit-export.md). It gets structured workouts onto Garmin
   devices without any API.

Schema order: Phase 4.1 takes `SchemaV2` (`reservedMinutes`), Phase 4.2 `SchemaV3`
(zone profiles). Integration models come in a later version.

## Design

The rules from [architecture.md](architecture.md#integrations-at-the-edges-introduced-when-built)
apply: Kinetfold stays the source of truth, Garmin types stay at the boundary, and a
protocol is added only where a test or preview needs a substitute.

### Layers

```
Features/Settings/          settings screen with an Integrations section (no settings screen exists yet)
Models/                     domain: HeartRateZoneProfile, zone resolution, activity matching, step mapping (pure, tested)
Persistence/                SwiftData: zone profiles, external activity references, remote workout links
Integrations/Garmin/        Garmin DTOs, the HTTP client, mapping DTO ⇄ domain, Keychain access
```

- **Garmin DTOs** (`Decodable` structs named after the API) live only in
  `Integrations/Garmin/` and are mapped to domain values right after decoding. A schema
  change at Garmin breaks the mapping tests, not the model.
- **One `GarminClient` type** with an injected transport. In Go terms, the transport is
  an `http.RoundTripper`-like protocol, with `URLSession` in the app and a stub in tests.
  This is the one protocol the tests need. Provider protocols such as
  `HeartRateZoneProvider` or `WorkoutSyncProvider` are added only when a second provider
  exists (Apple Health is the likely one). A mock-only protocol hierarchy is not built.
- **Concurrency:** the client is a `nonisolated` `Sendable` struct with `async`
  methods. Token state lives in an `actor` so that concurrent requests share one token
  refresh. Persistence writes stay on the main actor, like every other store operation.

### Credentials

- The personal API key and the access token go in the **Keychain** only
  (`kSecClassGenericPassword`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so they
  stay on this device: they are not synced through iCloud Keychain and are not restored
  onto another device from a backup). Never in SwiftData, UserDefaults, logs, crash
  reports, or the repository.
- The key's expiry date is not readable through the API. The user enters it, or the app
  learns it from the first rejected request, and the settings screen warns before it.
- Token handling: request a token on demand, cache it with its expiry, renew it shortly
  before expiry or after one `401`, and stop after a failed renewal. A rejected key
  shows "Reconnect" and is never retried in a loop.
- Logs use `Logger` with `.private` for every value derived from the API. Health values
  are never logged.

### Errors and rate limits

One error type maps transport and HTTP failures to what the user can act on: offline,
key missing, key expired or revoked, rate-limited (retry after a delay), Garmin
unavailable, and response not understood (schema changed). Rate-limited requests back
off exponentially and honor `Retry-After` if Garmin sends it (B3). Synchronization is
manual or at launch, never in a tight loop.

### Heart rate zone profiles

Built in [Phase 4.2](roadmap.md#phase-42-heart-rate-zones) without any import; the
import-related rules below only need the `source` field to exist.

Domain (plain values in `Models/`):

- `HeartRateZoneProfile`: scope (`general`, `running`, `cycling`), five zones with
  lower and upper bounds in BPM (inclusive integers, increasing, contiguous), a source
  (`manual` or `imported(provider)`), and `updatedAt` / `lastImportedAt`.
- **Resolution, deterministic:** for an activity, use its sport-specific profile, else
  the general profile, else no profile (targets show as "Zone 2" without BPM, as
  today). Strength and custom activities always use the general profile.
- **Manual profiles win.** An import never overwrites a manual profile. It is stored as
  a separate imported profile for the same scope, and the user chooses which one is
  active. Re-importing replaces only the previous import for that scope and provider.
- **Offline:** the last successful import stays stored and usable. A failed import
  changes nothing.

Workouts keep referencing zones by number (`IntensityTarget.heartRateZone(Int)`, the
existing payload format). BPM bounds are resolved when shown or executed, never stored
in templates or scheduled workouts. Sessions freeze the resolved bounds when they start
(Phase 4.2), and Phase 5's step progress refers to them
([domain-model.md](domain-model.md#endurance-execution-not-implemented-yet)).

Persistence: one `HeartRateZoneProfile` SwiftData model with the bounds as versioned
JSON, CloudKit-compatible (defaults, no unique constraints). It is added in a new schema
version (`SchemaV3`) with a migration test that opens a store written by the previous
version.

### Completed activity import

Domain:

- `ExternalActivity`: provider, external ID, sport, start, duration, distance, average
  and maximum heart rate. Only fields that the spec (B2) documents are mapped.
- **Idempotency:** a stored reference `(provider, externalID)` → session. Importing the
  same activity again updates nothing and creates nothing. Uniqueness is enforced in
  code, because CloudKit-compatible models cannot have unique constraints, and is tested.
- **Imported sessions** are `WorkoutSession`s with status completed, linked to the
  scheduled workout if matched, and marked with their source. They never replace a
  session the user recorded in Kinetfold. If both exist, they are shown together and
  the user decides.

Matching, conservative:

1. Candidates: planned or missed occurrences without a completed session, with the
   same activity kind, on the activity's local day.
2. Exactly one candidate → suggested match. Zero → unplanned session. Several →
   the user picks; nothing is matched automatically.
3. Planned time and duration only rank the candidates and never decide alone. The
   first version asks the user for every match. Automatic matching is a later option,
   once the matching has been tested with real data.

### Workout synchronization (Training API)

Kinetfold is the source of truth: it pushes, Garmin never changes Kinetfold's
workouts.

- `RemoteWorkoutLink` (device-local, like calendar links): occurrence ID, provider,
  remote workout ID, remote schedule ID, the `contentRevision` / snapshot hash that was
  sent, `syncedAt`, and the last error.
- **Diffing:** an occurrence needs sync when it has no link (create), its snapshot hash
  or day differs from the link (update), or it was skipped, cancelled, or deleted while
  it has a link (remove). Only remote workouts that have a link are ever deleted, so
  workouts the user created in Garmin Connect are never touched.
- **No duplicates:** the link is saved before the next push. A create that may have
  succeeded without a response (timeout) is reconciled against the remote list before
  it is retried, if the API allows listing. Otherwise this is an open question (B4).
- **Conflicts:** if the remote workout was edited or deleted in Garmin Connect, Kinetfold
  reports it and asks whether to overwrite or unlink. It never recreates a workout the
  user deleted.
- **Step mapping** from `WorkoutSnapshot`: `StepPhase` warm-up / active / recovery /
  rest / cool-down, `StepGoal` time / distance / open, `IntensityTarget` heart rate zone
  / pace / power, and `RepeatBlock` as a repeat group. The mapping is a pure function
  with a test per case. The Garmin side of the mapping is written only from the Training
  API schema (B4).

### FIT workout export

Evaluated in [fit-export.md](fit-export.md) and scheduled as
[Phase 4.3](roadmap.md#phase-43-fit-workout-export). In short: Garmin's FIT SDK licence
conflicts with AGPL-3.0, so the intended route is a small encoder in the app, gated on
confirming that writing one from the protocol documentation is allowed.

### Settings and UI

A Settings screen does not exist yet. When it is added:

- An Integrations section with one row per integration, each off by default.
- Garmin: status (not connected, connected and verified at a time, key expires soon,
  key rejected), the key entry (a secure field, never shown again), disconnect (deletes
  the key and token from the Keychain and keeps imported data unless the user also
  removes it), manual sync, last successful sync, and the last error in plain words.
- Features that need Training API access are listed as unavailable with the reason.
  "Connected" is shown only after a successful authenticated request.
- All strings in English and German, with Dynamic Type and VoiceOver support.

## Testing plan (for implementation)

All tests are deterministic and offline: a stub transport with fixtures taken from the
official spec or clearly marked synthetic, and fixed calendars and time zones.

- Token: acquisition, expiry, renewal after `401`, a revoked key, a missing key.
- Decoding: valid and invalid zone payloads (non-increasing bounds, gaps, missing
  zones).
- Zone resolution and manual-profile preservation.
- Activity import idempotency and matching (single, none, ambiguous, other activity
  kinds).
- Workout step mapping, sync diffing, idempotency, and conflicts.
- Network failure, rate limiting, and a migration test from the previous schema.
- The app with no integration enabled: the existing test suite unchanged.

## Manual validation

Only possible once B1 is cleared, with the maintainer's own Garmin account:

1. Create a personal key with the shortest expiry, exchange it for a token with the
   documented `curl` command, and record the response fields (B3) without the token
   itself.
2. Call each endpoint the spec lists for zones and activities, save the responses with
   the personal values replaced, and use them as test fixtures.
3. Revoke the key and confirm the app's handling of the rejected key.
4. For FIT export: import a generated workout file on each available device and record
   the result in this document.

## How to enable the real integration

1. Resolve B1 (terms) and B2 (spec). For workout sync, B4 and B5.
2. Schedule a roadmap phase for it, with its own schema version after Phase 4.2's
   `SchemaV3`.
3. Implement in the order: zone profiles (local), Garmin client and Keychain, zone
   import, activity import, then workout sync if the Training API is available.
4. Update the privacy manifest, App Privacy answers, and [releasing.md](releasing.md)
   before the first build with network access goes to TestFlight.
