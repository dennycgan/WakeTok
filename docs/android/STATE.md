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
- Native Android code: permission flow and All / Photos / Videos library
  access are in place. Open Settings on the refused page works. The
  interface stays English. Left swipe is off. Browse still shows a load
  failure on every page until Cap A3.
- Test baseline: full `flutter test`, 1385 passed at `c5406d5`, 1396 at
  `5610010`, 1398 at `9893e78` and 1424 at `292d8b0`, 0 failed. Android
  unit tests: 76 passed, including 50 guards.
- Distribution: signed APK on GitHub Releases.

## Capability Roadmap (top to bottom = execution order)
- [x] Cap A0: Build settings, guards, CI and read-only device survey
      (PHASE_HISTORY)
- [x] Cap A1: Proof of concept for playback and swiping
      (experiment branch, not merged; PHASE_HISTORY)
- [ ] Cap A2: Contracts, capabilities, permissions, All / Photos / Videos
      <-- YOU ARE HERE
- [ ] Cap A3: Browse, playback and gestures
      (video follows ADR-A004)
- [ ] Cap A4: Folder sources, Build a Pool, Saved pools
      (the owner first decides how Camera and Screenshots folders are
      recognised; see the device survey)
- [ ] Cap A5: "…" half-sheet, Move to Album, permanent delete
      (starts with a data-safety test on generated files)
- [ ] Cap A6: Favourites (test first, owner decides, then build)
- [ ] Cap A7: Share, Settings, first-launch guidance, app icon and copy
- [ ] Cap A8: Layout, partial access and stability checks
      (includes memory after long scrolling)
- [ ] Cap A9: Signed release

## Phase Roadmap (active capability only)
Cap A2: contracts, capabilities, permissions, All / Photos / Videos.
Legend: [x] done  [~] in progress  [ ] todo
- [x] A2.1 Pigeon: generate Kotlin and add the Android platform API —
      work `9893e78`, pull request #5. Mac check is in A2.4.
- [x] A2.2 Kotlin: permissions, media library queries and API
      implementation — work `8cf4b4b`. Device-A and Device-B accepted.
- [x] A2.3 Dart: capability injection, authorisation flow and copy —
      work `47536f1` and `292d8b0`, pull request #6. Device-A and
      Device-B accepted. Mac check is in A2.4.
- [ ] A2.4 Mac check of both shared pull requests, then close-out docs

## Now working on
- Goal: Cap A2, contracts, capabilities, permissions and All / Photos / Videos.
- Done: Cap A0, Cap A1, A2.1 (Pigeon Kotlin output and `AndroidPlatformApi`;
  `9893e78`, pull request #5), A2.2 (permissions and All / Photos / Videos;
  `8cf4b4b`; Device-A and Device-B accepted), A2.3 (capability injection,
  authorisation flow and copy; `47536f1`, `292d8b0`, pull request #6;
  Device-A and Device-B accepted). The Mac check of both shared pull
  requests is in A2.4.
- Next step: A2.4, Mac check of both shared pull requests, then close-out
  docs.

## Contract pointers
- Pigeon source: `pigeon/waketok_platform_apis.dart` (generates Dart, Swift
  and Kotlin). Kotlin output:
  `android/app/src/main/kotlin/com/dennycgan/waketok/generated/WaketokPlatformApis.g.kt`.
  Commit the Dart, Swift and Kotlin outputs together.
- Architecture tests: `test/architecture/`.
- Platform capabilities: `lib/domain/platform/platform_capabilities.dart`,
  bound by `lib/app/platform_capabilities_provider.dart`.
- Access-scope resume check: `lib/app/browse/access_scope_resume_check.dart`.
- Android guards: `android/app/src/test/kotlin/com/dennycgan/waketok/guards/`.
  Run them with `:app:testDebugUnitTest`.
- Kotlin host: `android/app/src/main/kotlin/com/dennycgan/waketok/host/`.
- Kotlin permission: `android/app/src/main/kotlin/com/dennycgan/waketok/permission/`.
- Kotlin library: `android/app/src/main/kotlin/com/dennycgan/waketok/library/`.
- Android CI: `.github/workflows/android.yml` (full `flutter test`, debug APK
  and guards).
- Device survey: `docs/android/device-survey.md`.
- Build settings, guards and CI: ADR-A003.
- Video surface, playback rules and first-frame target: ADR-A004.

## Do NOT touch
- `ios/`, `docs/STATE.md`, `docs/DECISIONS.md` and `docs/PHASE_HISTORY.md`,
  unless the owner approves a specific change.

## Known debt / intentionally deferred
| ID | Status | Capability | Logged | Item | Reason | Picks it up | Related ADR |
|---|---|---|---|---|---|---|---|
