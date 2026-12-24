# WakeTok Android: Engineering State

> Current Android state. Read this first before Android work.
> Facts only, no history. Update by rewriting the relevant line.
> - Decisions: [`DECISIONS.md`](DECISIONS.md) (Android) and
>   [`docs/DECISIONS.md`](../DECISIONS.md) (shared behaviour).
> - Completed phases: [`PHASE_HISTORY.md`](PHASE_HISTORY.md).
> - What is implemented: code and git win over this file.

## Project facts
- Branch: `android`. iOS is developed on `main`, which is merged into
  `android` often. `android` is merged into `main` at milestones, with merge
  commits only.
- Feature scope: iOS behaviour at `c5406d5`, with the differences in ADR-A001.
- Architecture: Flutter interface and shared Dart rules, Kotlin media layer,
  Pigeon in between (ADR-A002).
- Application id: `com.dennycgan.waketok`; debug builds add `.debug` and
  profile builds add `.profile`.
- SDK levels: minSdk 29. compileSdk and targetSdk follow Flutter, which sets
  both to 36 in 3.41.9.
- Release packaging fails until the owner adds release signing (Cap A9).
- Test devices: Device-B (Android 11, first priority) and Device-A
  (Android 10).
- Native Android code: none yet. `android/` is the generated Flutter scaffold
  with the A0.1 build settings, so the app cannot get past the photo
  permission check.
- Test baseline: full `flutter test`, 1385 passed at `c5406d5` and 1396 at
  `5610010`, 0 failed.
- Distribution: signed APK on GitHub Releases.

## Capability Roadmap (top to bottom = execution order)
- [x] Cap A0: Build settings, guards, CI and read-only device survey
      (PHASE_HISTORY)
- [ ] Cap A1: Proof of concept for playback and swiping
      (separate branch, not merged)
      <-- YOU ARE HERE
- [ ] Cap A2: Contracts, capabilities, permissions, All / Photos / Videos
- [ ] Cap A3: Browse, playback and gestures
- [ ] Cap A4: Folder sources, Build a Pool, Saved pools
      (the owner first decides how Camera and Screenshots folders are
      recognised; see the device survey)
- [ ] Cap A5: "…" half-sheet, Move to Album, permanent delete
      (starts with a data-safety test on generated files)
- [ ] Cap A6: Favourites (test first, owner decides, then build)
- [ ] Cap A7: Share, Settings, first-launch guidance, app icon and copy
- [ ] Cap A8: Layout, partial access and stability checks
- [ ] Cap A9: Signed release

## Phase Roadmap (active capability only)
Cap A1: owner-approved phases, simplified on 2026-12-24. One question: can a
Flutter feed with native Android video scroll fast and stably enough on
Device-B? There is no fixed sample, no comparison of dwell values (it starts at
80 ms) and no test of moving or deleting, which goes to the start of Cap A5.
ADR-A004 records the result and these changes to ADR-A001.
Legend: [x] done  [~] in progress  [ ] todo

- [x] A1.1 Test page on branch `android-poc-a1` (not merged): vertical feed of
      the phone's own photos and videos, one ExoPlayer drawn into a Flutter
      texture, and a simple log of first-frame times and results — work
      `7d13174`
- [ ] A1.2 Owner swipes on Device-B (internal storage and SD card) and Device-A
      in a profile build, then decides; ADR-A004 and a short report

## Now working on
- Goal: Cap A1, proof of concept for playback and swiping.
- Done: Cap A0; A1.1.
- Next step: A1.2, the owner's decision on Device-B, then ADR-A004 and a short
  report.

## Contract pointers
- Pigeon source: `pigeon/waketok_platform_apis.dart` (generates Dart and Swift;
  Kotlin output is added in Cap A2).
- Architecture tests: `test/architecture/`.
- Android guards: `android/app/src/test/kotlin/com/dennycgan/waketok/guards/`.
  Run them with `:app:testDebugUnitTest`.
- Android CI: `.github/workflows/android.yml` (full `flutter test`, debug APK
  and guards).
- Device survey: `docs/android/device-survey.md`.
- Build settings, guards and CI: ADR-A003.

## Do NOT touch
- `ios/`, `docs/STATE.md`, `docs/DECISIONS.md` and `docs/PHASE_HISTORY.md`,
  unless the owner approves a specific change.

## Known debt / intentionally deferred
| ID | Status | Capability | Logged | Item | Reason | Picks it up | Related ADR |
|---|---|---|---|---|---|---|---|
