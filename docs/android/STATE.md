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
- [~] Cap A0: Build settings, guards, CI and read-only device survey
      <-- YOU ARE HERE
- [ ] Cap A1: Proof of concept for playback, swiping, moving and deleting
      (separate branch, not merged)
- [ ] Cap A2: Contracts, capabilities, permissions, All / Photos / Videos
- [ ] Cap A3: Browse, playback and gestures
- [ ] Cap A4: Folder sources, Build a Pool, Saved pools
- [ ] Cap A5: "…" half-sheet, Move to Album, permanent delete
- [ ] Cap A6: Favourites (test first, owner decides, then build)
- [ ] Cap A7: Share, Settings, first-launch guidance, app icon and copy
- [ ] Cap A8: Layout, partial access and stability checks
- [ ] Cap A9: Signed release

## Phase Roadmap (active capability only)
Cap A0: owner-approved phases. Each code phase is a work commit, then a docs
commit after the owner accepts it. ADR-A003 is written in A0.5.
Legend: [x] done  [~] in progress  [ ] todo

- [x] A0.1 Build settings: minSdk 29, separate debug and profile application
      ids, backup and device transfer off, release packaging blocked without
      release signing. Work: `3c894d9`
- [x] A0.2 Android guards and CI: package, device-model, dependency and
      manifest guards with failing samples, including a check of the merged
      release manifest, and a workflow that runs on pushes to `android`.
      Work: `1683b75`, `ac6287b`
- [x] A0.3 Shared guard: a test that stops new platform checks in
      `lib/features/`, with exact counts for the three files that already have
      them. Merged to `main` in pull request #4, which also updated the
      checkout action in `flutter_test.yml`. Work: `e4af396`, `2b40105`
- [x] A0.4 Read-only device survey of Device-A and Device-B; only summary
      figures are published. Report: `docs/android/device-survey.md`
- [ ] A0.5 Close-out: debug build installed on both devices, sample list for
      Cap A1, ADR-A003 and the PHASE_HISTORY entry

## Now working on
- Goal: Cap A0, build settings, guards, CI and read-only device survey.
- Done: A0.1, A0.2, A0.3, A0.4.
- Next step: A0.5 close-out.

## Contract pointers
- Pigeon source: `pigeon/waketok_platform_apis.dart` (generates Dart and Swift;
  Kotlin output is added in Cap A2).
- Architecture tests: `test/architecture/`.
- Android guards: `android/app/src/test/kotlin/com/dennycgan/waketok/guards/`.
  Run them with `:app:testDebugUnitTest`.
- Android CI: `.github/workflows/android.yml` (full `flutter test`, debug APK
  and guards).
- Device survey: `docs/android/device-survey.md`.

## Do NOT touch
- `ios/`, `docs/STATE.md`, `docs/DECISIONS.md` and `docs/PHASE_HISTORY.md`,
  unless the owner approves a specific change.

## Known debt / intentionally deferred
| ID | Status | Capability | Logged | Item | Reason | Picks it up | Related ADR |
|---|---|---|---|---|---|---|---|
