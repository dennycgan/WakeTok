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
  During Cap A5 shared changes stay on `android` and reach `main` with the
  milestone (ADR-A013).
- Feature scope: iOS behaviour at `c5406d5`, with the differences in ADR-A001
  and the single exception in ADR-A010 (iOS Cap 38, Reset the current list).
- Architecture: Flutter interface and shared Dart rules, Kotlin media layer,
  Pigeon in between (ADR-A002).
- Application id: `com.dennycgan.waketok`; debug builds add `.debug` and
  profile builds add `.profile`.
- SDK levels: minSdk 29. compileSdk and targetSdk follow Flutter, which sets
  both to 36 in 3.41.9.
- Release packaging fails until the owner adds release signing (Cap A9).
- Test devices: Device-B (Android 11, first priority) and Device-A
  (Android 10).
  Both have the A5.1 profile build. Install nothing else until the phone check
  in A5.5, because it also tests the upgrade.
- Native Android code: permission flow, All / Photos / Videos library
  access, photos, video covers, video playback, media details, folder sources
  with their covers, Build a Pool and Saved pools are in place.
  Move to Album within one storage and permanent delete are in place. The test
  lock refuses every file that existed before it was set (ADR-A013).
  Open Settings
  on the refused page works. The interface stays English. Left swipe is off.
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
  1458 at `19e0133`, 1479 at `e03f26e`, 1502 at `ac97030`, 1524 at `b586321`,
  1518 at `97ae630`, 1535 at `e87805f`, 1543 at `81f54df`, 1546 at
  `c94a5fa`, 1642 at `93b2111`, 1676 at `e0760a6` and 1735 at `4fc610e`,
  0 failed.
  Android unit tests: 100 passed at `1051d68`, 119 at `a23f8b8`, 148 at
  `30771cf`, 158 at `7d3762b`, 184 at `e0a6fb8`, 199 at `5bd9a3c`, 192 at
  `abb7e95`, 320 at `b484530` and 352 at `641f35a`, including 53 guards.
- Swipe feel is judged on a profile build, not a debug build.
- Distribution: signed APK on GitHub Releases.

## Capability Roadmap (top to bottom = execution order)
- [x] Cap A0: Build settings, guards, CI and read-only device survey
      (PHASE_HISTORY)
- [x] Cap A1: Proof of concept for playback and swiping
      (experiment branch, not merged; PHASE_HISTORY)
- [x] Cap A2: Contracts, capabilities, permissions, All / Photos / Videos
      (PHASE_HISTORY)
- [x] Cap A3: Browse, playback and gestures
      (PHASE_HISTORY)
- [x] Cap A4: Folder sources, Build a Pool, Saved pools
      (PHASE_HISTORY)
- [ ] Cap A5: "…" half-sheet, Move to Album, permanent delete
      (starts with a data-safety test on generated and newly taken files)
      <-- YOU ARE HERE
- [ ] Cap A6: Favourites (test first, owner decides, then build)
      (already decided: Favourites joins the Android system albums in first
      place; Cap A4 reserves the place and does not show it)
- [ ] Cap A7: Share, Settings, first-launch guidance, app icon, copy and
      Reset the current list (ADR-A010; iOS Cap 38 is merged from `main` into
      `android`; reset uses the order currently selected in the order
      half-sheet without tapping Confirm first, ADR-081; verify on a real
      device that a newly added video appears after reset in both a folder
      source and a system album, that the same video restarts from 0 seconds
      after reset, and that a late system playback-stop event from the old
      video does not stop the new video; also check SD card removal, partial
      access and system Back; the Reset icon when zooming a photo now matches
      the order half-sheet, verify its size and vertical centring on a real
      device — shared visual change from `main`, no new Android ADR needed)
- [ ] Cap A8: Layout, partial access and stability checks
      (includes memory after long scrolling)
- [ ] Cap A9: Signed release

## Phase Roadmap (active capability only)
Cap A5: "…" half-sheet, Move to Album and permanent delete on Device-A and
Device-B.
Legend: [x] done  [~] in progress  [ ] todo

The phases run in this order, one at a time. A move within one storage can be
undone, so it comes before permanent delete. Copying and then deleting the
original is the most complex, so it comes last.

- [x] A5.0 Data-safety test, report and ADR-A011, on an experiment branch that
      is not merged. Passed on emulators, Device-B and Device-A.
- [x] A5.1 Contract (shared) and the file path and file name in the "…"
      half-sheet — pull request #17 and work `5bd9a3c` and `abb7e95`. Device-A
      and Device-B accepted.
- [x] A5.2 Move within one storage — work `e0760a6` (shared) and `b484530`.
      Passed on both emulators.
- [x] A5.3 Permanent delete — work `4fc610e` (shared) and `641f35a`.
      Passed on both emulators.
- [ ] A5.4 Copy, then delete the original; progress and recovery.
- [ ] A5.5 Check A5.2 to A5.4 on Device-B and Device-A, remove the test lock and
      close. The phones are checked once, here, before the lock is removed.

## Now working on
- Goal: Cap A5, "…" half-sheet, Move to Album and permanent delete.
- Done: Cap A0 to Cap A4 (PHASE_HISTORY); A5.0
  (`docs/android/poc/cap-a5-data-safety.md`); A5.1; A5.2; A5.3.
- Next step: A5.4, copy and then delete the original, with progress and
  recovery. The texts for progress, missing space and two remaining files must
  be decided first.
- Related decisions: ADR-A001 (Decisions 5 and 6: moving and deleting), ADR-A005
  (identifiers and library access), ADR-A009 (folder sources), ADR-A011
  (moving and deleting), ADR-A012 (file names) and ADR-A013 (moving within one
  storage, permanent delete and the test lock).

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
- Folder sources: `AndroidFolderApi` in the Pigeon source, its gateway
  `lib/platform/android_folder_gateway.dart`, the system albums and their rules
  in `lib/domain/source/android_system_albums.dart`, and the source list and
  covers in `lib/app/browse/android_asset_source_repository.dart`, names in
  `lib/features/main_browse/composition_source_labels.dart`. The identifiers in
  `AndroidSystemAlbumIds` are stored in Saved pools and must not change.
  ADR-A009.
- Source cache: `BrowseSnapshotCache` in
  `lib/app/browse/browse_session_providers.dart`. `clear()` changes its token,
  so a query that started earlier cannot write back. Android injects
  `browseLibraryStateReaderProvider`; iOS leaves it null and must not gain an
  extra wait. ADR-A009.
- Android guards: `android/app/src/test/kotlin/com/dennycgan/waketok/guards/`.
  Run them with `:app:testDebugUnitTest`.
- Kotlin host: `android/app/src/main/kotlin/com/dennycgan/waketok/host/`.
- Kotlin permission: `android/app/src/main/kotlin/com/dennycgan/waketok/permission/`.
  ADR-A005.
- Kotlin library: `android/app/src/main/kotlin/com/dennycgan/waketok/library/`.
  ADR-A005. `FolderCatalog` groups folders, `LibraryStateToken` tells whether
  the library changed, `VolumeScanner` leaves out an SD card that disappears.
  Log tag `WakeTokLibrary`: numbers only, no names, paths or identifiers.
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
- Moving and deleting: `AndroidMediaMutationApi` in the Pigeon source. Moving
  within one storage and permanent delete work; `cancelMove` and
  `takeInterruptedMove` wait for A5.4. ADR-A011, ADR-A013.
  - Dart: `androidMoveRepositoryProvider` and `androidDeleteRepositoryProvider`,
    both null on iOS; gateway
    `lib/platform/android_media_mutation_gateway.dart`.
  - Kotlin: `host/MoveCoordinator.kt` for the screen and
    `android/app/src/main/kotlin/com/dennycgan/waketok/mutation/` for the work.
    `MutationSession` runs one operation at a time for the whole process.
    `MediaWriter` is the only class that changes or deletes media, and it checks
    the lock (`LockRules`) itself.
  - Log tag `WakeTokMutation`: results, rules and times only, no names or paths.
  - Copy code to port from: `360fa3e` on `android-poc-a5`.
- File path row: `presentationFilePathRepositoryProvider`, null on iOS. File
  names keep their extension on Android, unlike ADR-079. ADR-A012.

## Do NOT touch
- `ios/`, `docs/STATE.md`, `docs/DECISIONS.md` and `docs/PHASE_HISTORY.md`,
  unless the owner approves a specific change.

## Known debt / intentionally deferred
| ID | Status | Capability | Logged | Item | Reason | Picks it up | Related ADR |
|---|---|---|---|---|---|---|---|
| A-001 | Accepted (phase) | Browse and playback | Cap A3 | Old video formats on Device-B. **WMV:** the nine videos with WMV content do not play. **AVI:** the one video with AVI content stops at 1:27:43 of 1:58:19, in playback and previews, while the progress bar goes on; other real AVI files with several sections may do the same | No new library for files that the phone's own gallery cannot play either. For AVI, try `Media3Avi` (MIT licence) first | Reopen when: more such files appear, another video stops early, Media3 adds support, a reliable small parser fits the current Media3, or another feature needs FFmpeg | ADR-A008 |
