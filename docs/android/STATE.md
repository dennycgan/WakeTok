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
  access, photos, video covers, video playback and media details are in
  place. Open Settings on the refused page works. The interface stays
  English. Left swipe is off.
  Back in Browse moves the app to the background, Back in Settings returns to
  Browse, and Back in the order half-sheet means Cancel. Scrubbing shows a
  preview frame. With Mute off, a video with sound stops music from other
  apps; with Mute on, or without an audio track, it does not.
- Old video formats on Device-B (debt A-001): the content decides, not the file
  name. The nine videos with WMV content fail with `unsupportedMedia` and show
  the message with Retry. The one video with AVI content (1.46 GB) stops at
  1:27:43 of 1:58:19 while the progress bar goes on. Files named WMV or AVI that
  most likely contain MP4 play normally. In the owner's check, every such file
  that the phone's own gallery could play also played in WakeTok. ADR-A008.
- Test baseline: full `flutter test`, 1385 passed at `c5406d5`, 1396 at
  `5610010`, 1398 at `9893e78`, 1424 at `292d8b0`, 1448 at `d2dce4c`,
  1458 at `19e0133` and 1479 at `e03f26e`, 0 failed. Android unit
  tests: 100 passed at `1051d68`, 119 at `a23f8b8`, 148 at `30771cf` and
  158 at `7d3762b`, including 50 guards.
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
- [x] A3.3 Playback core — work `a23f8b8`. One player on its own thread, a
      new texture for each video, first frame, rotation, loop, errors and
      recovery, background and return, screen kept on while playing, basic
      seek and Mute. Accepted on Device-A and Device-B with a profile build.
      First frame p90 on internal storage: 441 ms on Device-A (75 videos) and
      174 ms on Device-B (105 videos). SD card: 485 ms (30 videos). Longest
      time on the interface thread for one load: 8.9 ms on Device-A over 81
      loads. No crash and no uncaught `PlaybackApi` error.
- [x] A3.4 Controls and sound — work `30771cf`. Audio focus with Mute,
      unplugged headphones, short interruptions, no sound during a phone call,
      and scrub previews. Accepted on Device-A and Device-B with a profile
      build. The previews were replaced in A3.4d. Unplugged headphones, short
      interruptions and phone calls are covered by unit tests, not by a phone
      check; leaving the app or opening the notification shade while music
      starts was checked on Device-A only.
- [x] A3.4b Scrub release (shared) — work `e03f26e`, pull request #9. Playback
      starts at the time the finger stopped on, even if the lift moves it a
      little. Accepted on Device-A and Device-B with a 3 px limit. The limit
      is now 6 px, checked by a unit test with the one case that 3 px missed.
      Values and tuning: ADR-A006. Mac check is in A3.5.
- [x] A3.4c Scrub preview test — no product code. The system frame grabber
      was slow, and on one video it returned a picture 2.5 seconds early, most
      likely because of an edit list. A second player that stays open was faster and
      used the same timeline as the main player.
- [x] A3.4d Scrub previews from a second player — work `7d3762b`. A second
      ExoPlayer, paused and without sound, supplies the previews with the same
      exact seek as the main player. It opens on the first scrub of a video and
      is released when the video changes or the app leaves the foreground. The
      system frame grabber is no longer used for previews. This differs from
      ADR-A004 Decision 3 and is recorded in ADR-A007. Accepted on
      Device-A and Device-B with a profile build. A new preview takes p50
      282 ms and p90 572 ms on Device-A (28 previews), and 68 ms and 194 ms on
      Device-B (70 previews). The end of the video is covered by unit tests.
      A video with rotation data and HDR were not checked. Background,
      comparison with iOS and possible improvements: `scrubbing.md`.
- [~] A3.5 Acceptance and close-out
      - Done: the owner accepted Cap A3 on Android from the phone checks of each
        phase and from daily use, and waived a separate full checklist. The WMV
        and AVI files are accepted as known exceptions (debt A-001). ADR-A008.
      - Left: the Mac check of pull requests #7, #8 and #9, the reason for the
        iOS release rule in ADR-040, and PHASE_HISTORY.
      - Done when: the Mac check passes and Cap A3 is marked done.

## Now working on
- Goal: Cap A3, browse, playback and gestures.
- Done: A3.1 (`1051d68`) and A3.1b (`d2dce4c`, pull request #7), both accepted
  on Device-A and Device-B; A3.2 (`19e0133`, pull request #8);
  A3.3 (`a23f8b8`), A3.4 (`30771cf`), A3.4b (`e03f26e`, pull request #9) and
  A3.4d (`7d3762b`), accepted on both phones.
- Next step: the Mac check of the shared pull requests, then close Cap A3.
- Related decisions: ADR-A004 (playback), ADR-A005 (capabilities), ADR-A006
  (scrub release), ADR-A007 (scrub previews) and ADR-A008 (playback rules).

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
- Kotlin playback: `android/app/src/main/kotlin/com/dennycgan/waketok/playback/`
  (`PlaybackSession` holds the state on the interface thread, `VideoPlayer`
  runs the player on its own thread, `AudioSwitch` decides when to take audio
  focus, `ScrubPreviews` queues and keeps preview frames, `PreviewPlayer`
  decodes them on the second player). Log tag `WakeTokPlayback`: one line for
  each load and each preview, and one for each audio focus change.
- Video surface: `lib/app/android_video_surface.dart`, injected through
  `lib/app/video_surface_providers.dart`; events arrive in
  `lib/platform/android_playback_gateway.dart` from `AndroidPlaybackFlutterApi`.
- Late release velocity: `lib/core/gestures/delayed_release_scroll_behavior.dart`,
  switched by `preservesDelayedReleaseVelocity` in the platform capabilities.
- Scrub release: `scrubberLiftJitterCommit` in
  `lib/features/main_browse/scrubber_policy.dart`, switched by
  `ignoresScrubLiftJitter` in the platform capabilities. ADR-A006.
- Scrubbing background and possible improvements:
  `docs/android/scrubbing.md`. ADR-A006, ADR-A007.
- Android CI: `.github/workflows/android.yml` (full `flutter test`, debug APK
  and guards).
- Device survey: `docs/android/device-survey.md`.
- Build settings, guards and CI: ADR-A003.
- Video surface and first-frame target: ADR-A004. Playback rules: ADR-A008.

## Do NOT touch
- `ios/`, `docs/STATE.md`, `docs/DECISIONS.md` and `docs/PHASE_HISTORY.md`,
  unless the owner approves a specific change.

## Known debt / intentionally deferred
| ID | Status | Capability | Logged | Item | Reason | Picks it up | Related ADR |
|---|---|---|---|---|---|---|---|
| A-001 | Accepted (phase) | Browse and playback | Cap A3 | Old video formats on Device-B. **WMV:** the nine videos with WMV content do not play. **AVI:** the one video with AVI content stops at 1:27:43 of 1:58:19, in playback and previews, while the progress bar goes on; other real AVI files with several sections may do the same | No new library for files that the phone's own gallery cannot play either. For AVI, try `Media3Avi` (MIT licence) first | Reopen when: more such files appear, another video stops early, Media3 adds support, a reliable small parser fits the current Media3, or another feature needs FFmpeg | ADR-A008 |
