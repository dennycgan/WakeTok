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
- Native Android code: permission flow, All / Photos / Videos library
  access, photos, video covers and media details are in place. Open Settings
  on the refused page works. The interface stays English. Left swipe is off.
  Back in Browse moves the app to the background, Back in Settings returns to
  Browse, and Back in the order half-sheet means Cancel. Videos show their
  cover and then a failure message until A3.3.
- Test baseline: full `flutter test`, 1385 passed at `c5406d5`, 1396 at
  `5610010`, 1398 at `9893e78`, 1424 at `292d8b0`, 1448 at `d2dce4c` and
  1458 at `19e0133`, 0 failed. Android unit tests: 100 passed at `1051d68`,
  including 50 guards.
- Swipe feel is judged on a profile build, not a debug build.
- Distribution: signed APK on GitHub Releases.

## Capability Roadmap (top to bottom = execution order)
- [x] Cap A0: Build settings, guards, CI and read-only device survey
      (PHASE_HISTORY)
- [x] Cap A1: Proof of concept for playback and swiping
      (experiment branch, not merged; PHASE_HISTORY)
- [x] Cap A2: Contracts, capabilities, permissions, All / Photos / Videos
      (PHASE_HISTORY)
- [ ] Cap A3: Browse, playback and gestures
      (video follows ADR-A004)
      <-- YOU ARE HERE
- [ ] Cap A4: Folder sources, Build a Pool, Saved pools
      (the owner first decides how Camera and Screenshots folders are
      recognised, and how to list folders without blocking the interface
      thread; see the device survey)
- [ ] Cap A5: "…" half-sheet, Move to Album, permanent delete
      (starts with a data-safety test on generated files)
- [ ] Cap A6: Favourites (test first, owner decides, then build)
- [ ] Cap A7: Share, Settings, first-launch guidance, app icon and copy
- [ ] Cap A8: Layout, partial access and stability checks
      (includes memory after long scrolling)
- [ ] Cap A9: Signed release

## Phase Roadmap (active capability only)
Cap A3: browse, playback and gestures on Device-A and Device-B.
Legend: [x] done  [~] in progress  [ ] todo

The phases run in this order, one at a time. Each one ends with a code
review, the owner's check on the phones where it applies, passing CI and an
update of this file.

- [x] A3.1 Photos, media details and Back — work `1051d68`. Previews, sharp
      photos, moving GIFs, video covers, date and file size. Device-A and
      Device-B accepted.
- [x] A3.1b Swipe velocity (shared) — work `d2dce4c`, pull request #7. Quick
      swipes no longer snap back when the phone reports the lift late.
      Device-A and Device-B accepted. Mac check is in A3.5.
- [x] A3.2 Video surface and contract (shared) — work `19e0133`, pull request
      #8. Android-only Pigeon callbacks, an injected video surface with
      magnification, a play button after the system stops playback, and Back
      in Settings and the order half-sheet. The phone check of Back is in
      A3.3. Mac check is in A3.5.
- [ ] A3.3 Playback core
      - Scope: `media3-exoplayer` 1.11.2, one player on its own thread, first
        frame, rotation, loop, errors, background and return, screen kept on
        while playing.
      - Done when: about 50 videos on each phone show no black frame, wrong
        picture or leftover sound; first frame p90 is below 500 ms on internal
        storage; changing the surface blocks the interface thread for at most
        16 ms on Device-A over at least 40 changes; the log has no uncaught
        `PlaybackApi` error; Back in Settings and the order half-sheet works on
        both phones.
- [ ] A3.4 Controls and sound
      - Scope: scrubbing with preview frames, Mute, audio focus, unplugged
        headphones and short interruptions.
      - Done when: scrubbing is accurate, both Mute states are checked against
        another app playing music, and one tap resumes after headphones are
        unplugged.
- [ ] A3.5 Acceptance and close-out
      - Scope: the full Cap A3 checklist on both phones; a read-only check of
        the videos that cannot play, such as WMV, with a recommendation for
        the owner; the Mac check of the shared pull requests; ADR-A006 and
        PHASE_HISTORY.
      - Done when: the owner accepts the Cap and Cap A3 is marked done.

## Now working on
- Goal: Cap A3, browse, playback and gestures.
- Done: A3.1 (`1051d68`) and A3.1b (`d2dce4c`, pull request #7), both accepted
  on Device-A and Device-B; A3.2 (`19e0133`, pull request #8).
- Next step: A3.3, playback core.
- Related decisions: ADR-A004 (playback) and ADR-A005 (capabilities). ADR-A006
  is written in A3.5.

## Contract pointers
- Pigeon source: `pigeon/waketok_platform_apis.dart` (generates Dart, Swift
  and Kotlin). Kotlin output:
  `android/app/src/main/kotlin/com/dennycgan/waketok/generated/WaketokPlatformApis.g.kt`.
  Commit the Dart, Swift and Kotlin outputs together.
- Architecture tests: `test/architecture/`.
- Platform capabilities: `lib/domain/platform/platform_capabilities.dart`,
  bound by `lib/app/platform_capabilities_provider.dart`. ADR-A005.
- Access-scope resume check: `lib/app/browse/access_scope_resume_check.dart`.
  ADR-A005.
- Android guards: `android/app/src/test/kotlin/com/dennycgan/waketok/guards/`.
  Run them with `:app:testDebugUnitTest`.
- Kotlin host: `android/app/src/main/kotlin/com/dennycgan/waketok/host/`.
- Kotlin permission: `android/app/src/main/kotlin/com/dennycgan/waketok/permission/`.
  ADR-A005.
- Kotlin library: `android/app/src/main/kotlin/com/dennycgan/waketok/library/`.
  ADR-A005.
- Kotlin images: `android/app/src/main/kotlin/com/dennycgan/waketok/image/`
  (previews, sharp photos and temporary files).
- Video surface: `lib/app/android_video_surface.dart`, injected through
  `lib/app/video_surface_providers.dart`; events arrive in
  `lib/platform/android_playback_gateway.dart` from `AndroidPlaybackFlutterApi`.
- Late release velocity: `lib/core/gestures/delayed_release_scroll_behavior.dart`,
  switched by `preservesDelayedReleaseVelocity` in the platform capabilities.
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
