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
  1458 at `19e0133`, 1479 at `e03f26e`, 1502 at `ac97030`, 1524 at `b586321`
  and 1518 at `97ae630`, 0 failed.
  Android unit tests: 100 passed at `1051d68`, 119 at `a23f8b8`, 148 at
  `30771cf`, 158 at `7d3762b` and 184 at `e0a6fb8`, including 50 guards.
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
- [ ] Cap A4: Folder sources, Build a Pool, Saved pools
      <-- YOU ARE HERE
- [ ] Cap A5: "…" half-sheet, Move to Album, permanent delete
      (starts with a data-safety test on generated files)
- [ ] Cap A6: Favourites (test first, owner decides, then build)
      (already decided: Favourites joins the Android system albums in first
      place; Cap A4 reserves the place and does not show it)
- [ ] Cap A7: Share, Settings, first-launch guidance, app icon and copy
- [ ] Cap A8: Layout, partial access and stability checks
      (includes memory after long scrolling)
- [ ] Cap A9: Signed release

## Phase Roadmap (active capability only)
Cap A4: folder sources, Build a Pool, temporary pools and Saved pools on
Device-A and Device-B.
Legend: [x] done  [~] in progress  [ ] todo

The phases run in this order, one at a time. Each one ends with a code
review, the owner's check on the phones where it applies, passing CI and an
update of this file.

- [x] A4.1a Folder contract and rules (shared) — work `ac97030`, pull request
      #11. A separate Android-only Pigeon API for folders, its gateway, the
      Android list of system albums with its rules, naming of same-name
      folders, and a store for remembered folder names. Nothing is connected
      yet, so neither platform changes. Mac check is in A4.3.
- [x] A4.1b Source catalogue (shared) — work `b586321`, pull request #12. The
      Android source list and covers, names with their location, reasons for
      missing sources, and a check that drops cached sources when the media
      library has changed. Two small corrections also apply to iOS: the
      temporary pool refreshes its source list when opened, and an old query
      no longer refills a cleared cache. Mac check is in A4.3.
- [x] A4.2 Folders in Kotlin — work `e0a6fb8`. Folder list, folder contents,
      covers, library state, and queries that survive an SD card being removed.
      Checked on Device-A and Device-B. Removing the card and renaming a folder
      were not checked on a phone (owner's decision); unit tests cover them.
- [x] A4.2b Folder names and system albums (shared) — work `97ae630`, pull
      request #13. After the phone check, Camera is no longer a system album
      and a folder shows its parent. No change on iOS. Mac check is in A4.3.
- [ ] A4.3 Close-out. One Mac check of A4.1a, A4.1b and A4.2b, ADR-A009,
      PHASE_HISTORY and this file.

## Now working on
- Goal: Cap A4, folder sources, Build a Pool and Saved pools.
- Done: Cap A0 to Cap A3 (PHASE_HISTORY).
- Next step: A4.3, close-out of Cap A4.
- Decided for Cap A4 (ADR-A009 follows in A4.3): every folder with photos or
  videos in the media library is a source. A folder inside another folder shows
  its parent, one level only, and a folder on an SD card is marked, for example
  `Trips / Pictures - SD card`. Android has its own list of system albums,
  separate from iOS: Favourites (from Android 11, added in Cap A6), Screenshots,
  Videos and Screen Recordings. Camera is left out, because other apps also save
  downloads to the camera folder. A system album that is not recognised or has
  no items is hidden. A renamed or moved folder shows as not found and returns
  when its old path returns. New items appear after switching source or
  reopening a pool, without restarting the app as iOS needs. The database does
  not change.
- Related decisions: ADR-A001 (scope), ADR-A002 (architecture), ADR-A005
  (identifiers and library access).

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
- Source cache: `BrowseSnapshotCache` in
  `lib/app/browse/browse_session_providers.dart`. `clear()` changes its token,
  so a query that started earlier cannot write back. Android injects
  `browseLibraryStateReaderProvider`; iOS leaves it null and must not gain an
  extra wait.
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

## Do NOT touch
- `ios/`, `docs/STATE.md`, `docs/DECISIONS.md` and `docs/PHASE_HISTORY.md`,
  unless the owner approves a specific change.

## Known debt / intentionally deferred
| ID | Status | Capability | Logged | Item | Reason | Picks it up | Related ADR |
|---|---|---|---|---|---|---|---|
| A-001 | Accepted (phase) | Browse and playback | Cap A3 | Old video formats on Device-B. **WMV:** the nine videos with WMV content do not play. **AVI:** the one video with AVI content stops at 1:27:43 of 1:58:19, in playback and previews, while the progress bar goes on; other real AVI files with several sections may do the same | No new library for files that the phone's own gallery cannot play either. For AVI, try `Media3Avi` (MIT licence) first | Reopen when: more such files appear, another video stops early, Media3 adds support, a reliable small parser fits the current Media3, or another feature needs FFmpeg | ADR-A008 |
