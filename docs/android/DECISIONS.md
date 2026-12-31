# WakeTok Android: Decision Log (ADR)

> Decisions that apply only to Android. Behaviour shared by both platforms is
> governed by [`docs/DECISIONS.md`](../DECISIONS.md). Android differs from it
> only where an entry below says so.
> Each entry is immutable: never edit or delete its reasoning. To overturn a
> decision, add a new entry and change only the old entry's Status line.
> Numbering starts at ADR-A001. Append new entries at the end.
>
> Status values: Proposed | Accepted (date) | Superseded by ADR-Axxx (date) |
> Reverted-in-code (date, reason).
> - A decision with code is Accepted once the code is on `android` and the
>   owner has accepted the result. The date is the anchor commit's date.
> - A docs-only decision is Accepted once the owner has approved it and it is
>   committed. The date is that commit's date.
> - A decision based on an experiment cites the experiment branch commit and
>   its report in `docs/android/poc/`. Experiment code is not merged.
>
> Test devices are named by code only: Device-A (Android 10) and Device-B
> (Android 11). Device-B has priority when the two conflict.

---

## ADR Template
- Status:
- Commit/PR anchor:
- Plain summary (owner reads this):
- Context / what problem forced this:
- Decision (what was chosen):
- Rejected alternatives (why not):
- Consequences / constraints accepted:

---

## ADR-A001: Scope of the first Android version

- Status: Accepted (2026-12-24); Decision 1 partially amended by ADR-A010 (2026-12-29)
- Commit/PR anchor: docs-only decision, no code; this commit
- Plain summary (owner reads this):
  The first Android version does what the iPhone app does at one fixed commit,
  except where Android works differently. Adding to an album moves the file,
  delete is permanent, and Live Photos, the left swipe and cloud photos are
  left out.
- Context / what problem forced this:
  The iPhone app is built on PhotoKit. Android has no equivalent for some of
  it: an album is a real folder, a file is in exactly one folder, and there is
  no user-visible recently deleted album on either test device. The scope needs
  a fixed reference because iOS V2 continues on `main`.
- Decision (what was chosen):
  1. **Reference.** Feature scope is frozen at `c5406d5` (iOS Caps 1 to 37).
     iOS V2 and later are out. Shared code keeps merging from `main`; Android
     does not show entries for features it does not have.
  2. **Supported systems.** Android 10 and 11 are accepted on real devices.
     Android 13 and 14 media permissions are implemented and checked on
     emulators only. Everything else from Android 10 up may install but is
     described as not verified. Tablets, foldables and landscape are not
     supported and must not crash.
  3. **Left out.** Live Photo motion, replay and badge (motion photos show as
     stills), cloud media, the left swipe to the WakeTok album with its tip and
     settings, and a Chinese interface.
  4. **Albums are folders.** Sources are folders identified by storage volume
     and folder id. The only system groups are Videos, Camera, Screenshots and,
     from Android 11, Favourites.
  5. **Add to Album becomes Move to Album.** Both existing entries stay. Moving
     between internal storage and an SD card is supported from Android 11.
  6. **Delete is permanent.** The button and an in-app confirmation both say
     "Delete permanently". The system may ask again. WakeTok does not use the
     system trash and offers no restore.
  7. **Favourites.** Available from Android 11, hidden on Android 10. The media
     library flag is the reference; syncing with the phone's own gallery is not
     promised. The final behaviour is decided in Cap A6 after testing.
  8. **Partial access (from Android 13).** Browse, share, item details and
     permanent delete work on visible items. Pools, moving and favourites do
     not.
  9. **Location.** Not shown. Moving keeps it. Sharing removes it from photos
     and keeps it in videos, as on iOS.
  10. **Capture time.** The first valid value of capture time, file modified
      time and date added is used for ordering and display.
  11. **Text.** English only, at a fixed size that ignores the system font
      size.
  12. **Distribution.** A signed APK on GitHub Releases, not Google Play. The
      app is registered for Android developer verification before release.
- Relation to iOS ADRs:
  - **General rule.** Where an iOS ADR covers Live Photo motion, the left swipe
    or cloud download together with other behaviour, only that part falls away.
    The rest applies.
  - **Not applicable:** ADR-037, ADR-063 and ADR-071 (Live Photo only);
    ADR-070 and ADR-074 (iPhone build only).
  - **Partly applicable:**
    - ADR-019: the Live Photo surface and play-once lifecycle do not apply. The
      `clearPlaybackPool` contract (Decision 3) and the shared Mute preference,
      unmuted by default (Decision 9), apply.
    - ADR-025, ADR-034 and ADR-036: cloud download, network failure and related
      copy do not apply. The layer model, neighbour preheating, waiting
      indicators and Retry apply to local loading.
    - ADR-029: cancelling on leave and `load` as the single video prepare that
      always completes (Decisions 3 and 4) apply. Its dwell value does not.
    - ADR-041: the left swipe does not apply. Under partial access the album
      list stays unavailable.
    - ADR-052: Live Photo replay does not apply. The size row and the second
      album entry apply.
    - ADR-060: the two first-launch steps apply. The rules about the left-swipe
      tip do not.
  - **Not binding on Android: dwell values.** The iOS dwell times before layer 2
    starts (300 ms in ADR-035, which replaced 500 ms in ADR-029 Decision 2, and
    80 ms for a first visit to a local item, set in code without an ADR) were
    chosen for iOS. Cap A1 compares 0, 80 and 300 ms on the test devices and a
    new Android ADR records the value. Retry skips the dwell, as on iOS.
  - **Different on Android:** ADR-050 (delete is permanent and the app asks
    first), ADR-048 (a move also invalidates the source folder), ADR-059
    (partial access starts at Android 13), ADR-062 (always English), ADR-077
    (Android edge effect instead of the iOS bounce), ADR-078 (audio focus
    instead of the iOS audio session).
  - Every other accepted iOS ADR about shared behaviour applies.
- Rejected alternatives (why not):
  - A read-only first version: rejected by the owner; organising and deleting
    are part of the product.
  - Using the Android 11 system trash: neither the system nor WakeTok would
    offer a way to restore, and the files would keep using space for 30 days.
  - Copying into the target folder instead of moving: leaves two files, which
    is not how folder albums work on the test devices.
  - Following iOS V2 as it ships: the scope would have no fixed end.
- Consequences / constraints accepted:
  - A wrong delete cannot be undone.
  - On Android 11 the system asks for confirmation for each move, favourite or
    delete of a file that another app created.
  - The privacy policy page covers iOS only and must be extended before the
    first Android release.

---

## ADR-A002: Android architecture and technology stack

- Status: Accepted (2026-12-25); Decision 7 partially amended by ADR-A011 (2026-12-30); Consequences partially amended by ADR-A013 (2026-12-31)
- Commit/PR anchor: `9893e78` (pull request #5), `8cf4b4b`, `47536f1` and
  `292d8b0` (pull request #6)
- Plain summary (owner reads this):
  Android reuses the Flutter interface and all product rules. Only the native
  media layer is new, written in Kotlin. Differences between the platforms are
  set in one place at app start.
- Context / what problem forced this:
  ADR-001 kept Flutter so that an Android version stays possible, and requires
  the Android media layer to pass its own proof of concept. The shared code
  currently creates iOS hosts without a condition, and its video surface exists
  for iOS only.
- Decision (what was chosen):
  1. **Dart decides, Kotlin executes.** Sources, order, shuffle, queue and
     feature availability are decided in Dart. Kotlin reports facts and
     performs operations.
  2. **Capabilities are injected.** Capability types live in `lib/domain/` and
     are bound in `lib/main.dart`. Features read values. The video surface is
     injected the same way. Three kinds stay separate: product capabilities,
     access scope, and whether the current item can be acted on.
  3. **No platform check as a switch.** Features add no platform checks.
     Flutter tests report Android as the default platform, so a check for
     Android would change most existing tests. The default binding keeps
     today's behaviour.
  4. **One Pigeon source, separate Android API.** Android-only operations go
     into their own host API. Nothing is added to `PhotoLibraryApi`, existing
     enums or required DTO fields for Android alone, because that would break
     the hand-written Swift implementation.
  5. **Kotlin packages** under `com.dennycgan.waketok`: `host`, `permission`,
     `library`, `image`, `playback`, `mutation`, `share`. Only `host` imports
     generated code. The other packages do not call each other. Dependencies
     are passed by hand.
  6. **Media.** MediaStore for the library, `loadThumbnail` for layer 1,
     screen-sized decoding for layer 2 stills, Media3 ExoPlayer for video. A
     Flutter texture is the first choice for the video surface and a platform
     view is the fallback; Cap A1 decides.
  7. **Moving between volumes.** Copy to a pending file, verify, publish,
     re-check the original, then ask to delete it. If any check is uncertain,
     both files stay and the user is told. After a restart only unpublished
     temporary files are cleaned; a published file is never deleted
     automatically. The unredacted original must be readable, so
     `ACCESS_MEDIA_LOCATION` is declared for this purpose only.
  8. **Permissions.** `READ_EXTERNAL_STORAGE` (to API 32),
     `WRITE_EXTERNAL_STORAGE` (to API 29), `READ_MEDIA_IMAGES`,
     `READ_MEDIA_VIDEO`, `READ_MEDIA_VISUAL_USER_SELECTED` and
     `ACCESS_MEDIA_LOCATION`. The release build never declares `INTERNET`.
     Automatic backup and device transfer are off.
  9. **Versions.** minSdk 29, compileSdk and targetSdk 36. The current Flutter,
     Kotlin, AGP, Gradle and JDK versions stay. Approved direct additions:
     `media3-exoplayer` 1.11.2, `exifinterface` 1.4.1,
     `kotlinx-coroutines-android` 1.8.1, `core-ktx` 1.17.0 and `junit` 4.13.2.
     Cap A1 confirms that they build and work together. Debug builds use the
     `.debug` application id suffix.
- Rejected alternatives (why not):
  - A separate native Android app: duplicates every product rule.
  - Existing gallery or player plugins: they bypass the shared contracts and do
    not give control over the first frame and cancellation.
  - Adding Android methods to `PhotoLibraryApi`: breaks the iOS build.
- Consequences / constraints accepted:
  - Shared changes go to `main` as small pull requests and are checked on iOS.
  - Any further dependency, permission or SDK change needs owner approval and a
    new entry.

---

## ADR-A003: Android build settings, architecture guards and CI

- Status: Accepted (2026-12-24)
- Commit/PR anchor: `3c894d9` (build settings), `1683b75` and `ac6287b`
  (Android guards and CI), `e4af396` and `2b40105` (shared guard and
  `flutter_test.yml`, pull request #4)
- Plain summary (owner reads this):
  Debug, profile and release builds can be installed side by side, app data is
  never backed up, and a release package cannot be built without the owner's
  signing key. Tests stop code that breaks the agreed structure, and every push
  to `android` runs them.
- Context / what problem forced this:
  The generated Flutter scaffold signed release builds with the debug key,
  allowed system backup and gave every build type the same application id. The
  rules in ADR-A002 were only written down, so nothing stopped later code from
  breaking them.
- Decision (what was chosen):
  1. **Build types.** Debug adds `.debug` to the application id and profile adds
     `.profile`. ADR-A002 named only the debug suffix. Profile needs its own
     because the Flutter plugin copies it from debug before the debug suffix is
     set; without one it would take the release application id.
  2. **Release signing.** Packaging a release APK or bundle fails when release
     signing is missing or uses the debug key. The check is attached to
     packaging only, so debug and profile builds, tests and manifest merging
     need no signing setup. CI never handles a key.
  3. **Backup.** `allowBackup="false"` covers Android 10 and 11. From Android
     12 some phones still transfer app data between devices, so data extraction
     rules exclude all nine storage domains from cloud backup and device
     transfer. `fullBackupContent` is not needed.
  4. **Kotlin guards.** JUnit tests read the source files. Only `host` may use
     generated code, which goes in `com.dennycgan.waketok.generated`. The
     feature packages (`permission`, `library`, `image`, `playback`, `mutation`,
     `share`) may not use each other or `host`; they may use classes in the root
     package. Code may not read the device model, manufacturer, brand or similar
     identity fields.
  5. **Dependency guard.** The app module may declare only the libraries
     approved in ADR-A002, at the exact versions.
  6. **Manifest guard.** Source manifests and the merged release manifest share
     one permission allowlist, taken from ADR-A002; only the debug and profile
     manifests may add `INTERNET`. The main and merged release manifests must
     disable backup. The merged release manifest must also have the release
     application id, minSdk 29 and targetSdk 36. A source manifest may use
     `tools:node="remove"` to drop a permission that a library adds. The merged
     release manifest may also contain the app-private signature permission that
     AndroidX adds,
     `com.dennycgan.waketok.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`.
  7. **Shared guard.** `lib/features/` may not gain platform checks. The three
     files that already have them are listed with exact counts, so a lower
     count must also be written down and cannot grow back.
  8. **CI.** `.github/workflows/android.yml` runs on pushes to `android`, with
     two separate jobs: the full `flutter test`, and a debug APK followed by the
     Kotlin tests and guards. `flutter_test.yml` still runs only for `main`.
- Rejected alternatives (why not):
  - Extending `flutter_test.yml` to the `android` branch, as first planned: it
    would change the CI that iOS depends on.
  - A separate Gradle task for the merged manifest: a JUnit test shares the
    rules with the source check and can prove that a violation fails.
  - Fixing compileSdk and targetSdk in the build file: they follow Flutter, and
    the guard reports any change of targetSdk.
  - A maximum instead of an exact count in the shared guard: a removed check
    could come back unnoticed.
- Consequences / constraints accepted:
  - No release package can be built until the owner adds signing in Cap A9.
    Performance checks use profile builds.
  - A new library, version or permission needs owner approval, a new entry and
    a change to the guard.
  - `media3-exoplayer` 1.11.2 adds `ACCESS_NETWORK_STATE` and `WAKE_LOCK`,
    which ADR-A002 does not allow. Cap A1 checks that playback works with both
    removed. If it does not, the owner decides.
  - When iOS work removes a platform check from `lib/features/`, the count in
    the shared guard must be lowered in the same change.
  - The guards catch mistakes, not deliberate workarounds. Review still
    matters.

---

## ADR-A004: Video playback in the Android feed, decided by Cap A1

- Status: Accepted (2026-12-24)
- Commit/PR anchor: docs-only decision; this commit. Experiment: `7d13174` on
  branch `android-poc-a1`, not merged. Report:
  [`poc/cap-a1-playback.md`](poc/cap-a1-playback.md)
- Plain summary (owner reads this):
  A Flutter feed with native Android video is fast and stable enough on
  Device-B, so Android keeps this architecture. Video is drawn into a Flutter
  texture. Videos on an SD card start more slowly, and that is accepted.
- Context / what problem forced this:
  ADR-001 requires the Android media layer to pass its own proof of concept,
  and ADR-A002 left the video surface to Cap A1. The owner simplified Cap A1 to
  one question: can a Flutter feed with native Android video scroll fast and
  stably enough on Device-B?
- Decision (what was chosen):
  1. **Architecture.** Keep Flutter with a Kotlin media layer. The owner
     accepts the feel of swiping on Device-B. Device-A works.
  2. **Video surface.** A Flutter texture. On Android 10 it is a
     `SurfaceTexture`; from Android 11 it is a `SurfaceProducer`. The choice
     depends on the system version only.
  3. **One player, one texture per video.** A single ExoPlayer is reused. Each
     video gets a new texture, and the previous texture is released as soon as
     the player uses the new one. The cover stays underneath until the first
     frame of the current request arrives.
  4. **Switching.** Leaving a page stops playback at once. The new texture is
     set only after the dwell, when the player is normally idle.
  5. **Rotation.** With a `SurfaceProducer` Flutter must rotate the video. The
     size reported by `VideoSize` is already rotated and must not be swapped
     again.
  6. **Decoder fallback is on.** If the first decoder cannot start, Media3 tries
     the next one.
  7. **Dwell.** 80 ms for video. Other values were not compared.
  8. **First-frame target.** p90 below 500 ms, from binding the player to the
     first frame, for videos on internal storage. It does not apply to SD cards.
  9. **Libraries and permissions.** `media3-exoplayer` 1.11.2 builds and plays
     with `ACCESS_NETWORK_STATE` and `WAKE_LOCK` removed. With it,
     `exifinterface`, `core-ktx` and `kotlinx-coroutines-android` still resolve
     to the versions approved in ADR-A002. They are first used directly in later
     Caps.
- Changes to earlier decisions:
  - **ADR-A001:** Cap A1 did not compare 0, 80 and 300 ms. Decision 7 above
    replaces that comparison.
  - **ADR-A002, Decision 6:** the video surface is decided here. ADR-A002 stays
    Proposed until the Cap A2 code lands.
  - The tests of moving and deleting files, first planned for Cap A1, move to
    the start of Cap A5.
- Rejected alternatives (why not):
  - A native platform view: only needed if textures failed, and they did not.
  - `SurfaceProducer` on Android 10: the hardware decoder on Device-A refuses
    the number of buffers it needs, and the software decoder then shows a green
    strip because cropping is not applied.
  - One shared texture for all videos: it still holds the last picture, so the
    previous video flashed for one frame.
  - Waiting a fixed number of frames before removing the cover: it only hides
    the timing problem.
  - A second player that prepares the next video: internal storage does not
    need it. On the SD card the wait is for reading the file, and a second
    player would compete for the same slow card.
- Consequences / constraints accepted:
  - Memory was checked by design, not by a long test. At most one finished
    texture is kept, and releasing it frees its buffers. Long scrolling in the
    real app is checked in Cap A8.
  - On Device-A, setting a new texture blocked the interface thread for more
    than 16 ms in 20 of 43 cases, up to 117 ms. The owner saw no stutter.
    Cap A3 must avoid this in production code.
  - Photos were shown as thumbnails only. Sharp photos belong to Cap A3.
  - Android 12 and later were not tested.

---

## ADR-A005: Photo access, library order and platform capabilities on Android

- Status: Accepted (2026-12-25)
- Commit/PR anchor: `9893e78` (contract, pull request #5), `8cf4b4b` (Kotlin),
  `47536f1` and `292d8b0` (shared Dart, pull request #6)
- Plain summary (owner reads this):
  WakeTok can ask for photo access on Android and always leaves a way forward
  after a refusal. All, Photos and Videos match the phone's media library,
  newest first. If the user changes access in system settings and returns,
  the feed follows. Nothing changes on iOS.
- Context / what problem forced this:
  Android does not say whether a permission was never requested or can no
  longer be requested. Most photos on the test devices have no capture time.
  The shared code assumes iOS rules for language, settings and returning from
  system settings.
- Decision (what was chosen):
  1. **Access states.** No new enum values. Full access is `authorized`.
     Only photos or only videos (from Android 13), or selected items only
     (from Android 14), is `limited`. `restricted` is never reported.
  2. **Refusal.** While the system can still show its dialog, the request page
     stays. When it cannot, the refused page opens and leads to the app's
     system settings. Kotlin keeps one flag, "a request finished without
     access", and clears it as soon as access is seen. Access itself is never
     stored; it is checked every time.
  3. **Permissions declared.** `READ_EXTERNAL_STORAGE` (to API 32),
     `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO` and
     `READ_MEDIA_VISUAL_USER_SELECTED`. The other permissions in ADR-A002 wait
     for Cap A5.
  4. **Library contents.** Photos and videos on every external storage volume,
     without pending items and, from Android 11, without trashed items. Totals,
     lists and existence checks share one filter. A failed query is an error,
     never an empty library. Without access every library call reports
     `unauthorized`.
  5. **Order.** Newest first by the time in ADR-A001 Decision 10. Items without
     any valid time come last. Equal times are ordered by volume and id, so the
     order is stable. Sorting is done in Kotlin memory, not in the query.
  6. **Identifiers.** Media is `volume:id` and a folder is `volume:bucket_id`,
     split at the last colon and never containing `|`. The volume is part of
     the identifier because queries and content addresses need it.
  7. **Capabilities.** `lib/main.dart` checks the platform once and injects
     values and implementations. The defaults are the iOS values. A Cap adds a
     capability only when it uses it.
  8. **Returning from system settings.** Differs from ADR-058 Decision 4 and
     ADR-059 Decision 4, on Android only. The app records access when it goes
     to the background, and the visible items when access is partial. If either
     differs on return, the current round reloads through the existing
     access-scope authority. Full access is not compared item by item, so new
     photos do not interrupt browsing. Android also refreshes access at once on
     return; iOS still waits 300 ms.
  9. **Contract changes.** The Pigeon source generates Dart, Swift and Kotlin.
     All three outputs are committed together. The generated Kotlin is on
     `main`.
- Rejected alternatives (why not):
  - Opening the refused page after the first refusal: the system still allows
    one more request.
  - Sorting in the MediaStore query: the allowed expressions differ between
    system versions, and the rule could not be unit tested.
  - `TargetPlatform.android` as a switch: Flutter tests report Android by
    default.
  - Following ADR-058 unchanged: Android can change access without closing the
    app, so old content would stay on screen.
  - Reporting which media types are visible: no screen uses it yet.
- Consequences / constraints accepted:
  - Closing the system dialog without choosing looks the same as a request the
    system no longer shows, so it can open the refused page. Settings still
    works from there.
  - With only photos or only videos allowed on Android 13, a new item reloads
    the round on return.
  - Partial access was checked on an API 37 emulator. Android 13 and 14 are
    checked in Cap A8.
  - `listAssetSources` is synchronous in the shared contract. Cap A4 must
    decide how to list folders without blocking the interface thread.

---

## ADR-A006: Scrub release ignores finger-lift jitter on Android

- Status: Accepted (2026-12-26)
- Commit/PR anchor: `e03f26e` (shared Dart, pull request #9)
- Plain summary (owner reads this):
  When you stop on a time and lift your finger, playback starts at the time
  you stopped on, even if the lift moves your finger a little. The time in the
  bubble can still flicker for a moment during the lift. Nothing changes on
  iOS. The three numbers below can be tuned after longer use.
- Context / what problem forced this:
  Lifting the finger moves it slightly just before the phone reports the lift.
  One logical pixel is about 4 seconds on a 23-minute video, 20 seconds on a
  2-hour video and 36 seconds on a 4-hour video. The Cap 19.8 rule (`b94db5f`)
  commits the last second painted in the bubble. That is enough on iOS. On
  Android the jitter itself is often painted, so playback started away from
  the time the user had stopped on.
- Decision (what was chosen):
  1. **Rule.** On release, use the second the finger rested on when it left
     that second only just before the lift and moved only a little. Otherwise
     keep the Cap 19.8 rule. A drag without a rest is not changed.
  2. **Parameters.** In `lib/features/main_browse/scrubber_policy.dart`:

     | Constant | Value | Meaning | Measured on Device-A and Device-B |
     |---|---|---|---|
     | `kScrubRestMinShownMs` | 150 ms | A second shown this long counts as a rest | Chosen, not measured |
     | `kScrubLiftMaxSinceRestMs` | 150 ms | Longest time from leaving the rest to the lift | Jitter: 2 to 126 ms |
     | `kScrubLiftMaxMovePx` | 6 logical px | Longest finger travel since the rest | Jitter: 0.3 to 3.1 px |

  3. **Switch.** `ignoresScrubLiftJitter` in the platform capabilities: on for
     Android, off by default and on iOS.
  4. **Evidence.** In the last phone check, 16 of 38 releases had jitter after
     a rest. A 3 px limit corrected 15. The other moved 3.05 px and started
     110 seconds away, so the limit became 6 px. A unit test covers that case.
- How to tune:
  - Record a log on a profile build and read the `liftJitter` lines: `restSec`,
    `restLeftMs`, `restMovedPx` and `restUsed`.
  - Playback starts away from the time the user stopped on, with
    `restUsed=false`: the limit that `restLeftMs` or `restMovedPx` exceeds is
    too small.
  - Playback jumps back after a deliberate quick nudge, with `restUsed=true`:
    the limits are too large. Lower `kScrubLiftMaxMovePx` first, but not below
    the measured 3.1 px.
  - A new value needs a new entry that names this one, with the measurements,
    and updated unit tests.
- Rejected alternatives (why not):
  - The iOS rule alone: it ignores only a last move that was never painted.
  - A 3 px limit: the measured jitter already reached 3.05 px.
  - Showing the bubble late to hide the flicker: every drag would feel slow.
  - Turning it on for iOS: the drift was not reported there after Cap 19.8.
- Consequences / constraints accepted:
  - A deliberate nudge of up to 6 px that ends within 150 ms returns to the
    rest. On a 4-hour video that can be about 216 seconds. Pausing briefly
    before the lift avoids it.
  - The bubble can flicker during the lift.
  - Precision is limited by the width of the bar: on long videos not every
    second can be selected.

---

## ADR-A007: Scrub previews come from a second player

- Status: Accepted (2026-12-26)
- Commit/PR anchor: `7d3762b`; replaces the previews in `30771cf`
- Plain summary (owner reads this):
  The small picture shown while scrubbing now comes from a second, silent
  player. It shows the same frame as the main player after release, also on
  edited videos, and it appears faster. The cost is a second decoder while a
  video is being scrubbed. Nothing changes on iOS.
- Context / what problem forced this:
  A3.4 used the system frame grabber. On one video of Device-A its pictures
  were about 2.5 seconds early, most likely because the system and Media3 read
  the edit list of a file differently. It also started a new decoder for every
  frame, and Device-A sometimes needed more than a second. It could not open
  the AVI file on Device-B.
- Decision (what was chosen):
  1. **Second player.** A second ExoPlayer supplies previews only: paused, no
     sound, no subtitles, no audio focus. It uses the same exact seek as the
     main player and prefers the hardware decoder, with fallback on.
  2. **Any frame of the seek counts.** The frame shown after the seek is the
     preview, however far it is from the target. The main player shows the same
     one. There is no time limit.
  3. **Reported time.** Kotlin returns the requested time, not the frame time.
     Dart rejects pictures more than 1 second away, which would hide correct
     pictures of screen recordings. The real difference is in the log
     (`deltaMs`).
  4. **Lifetime.** It opens on the first scrub of a video, at the target. It is
     released when the video changes, the feed is cleared or the app leaves the
     foreground. A picture in progress is stopped at once.
  5. **Picture path.** Decoder to `SurfaceTexture`, scaled by the GPU, read
     back, JPEG. Never `ImageReader`: a private decoder format on Device-A
     crashes the app in native code.
  6. **Limits.** About 1 second of media is kept ahead. One picture may take
     3 seconds. A video that failed is not tried again until it is shown again.
     The cache of 64 pictures stays.
- Changes to earlier decisions:
  - **ADR-A004, Decision 3** (a single ExoPlayer): still true for playback. The
    second player never plays and never prepares the next video.
  - **ADR-040, Decision 13** (Dart rejects pictures more than 1 second away):
    has no effect on Android because of Decision 3 above. The same exact seek
    takes its place.
- Rejected alternatives (why not):
  - Correcting the system pictures by a fixed offset: the offset depends on the
    file.
  - Keeping the system frame grabber as a fallback: it can show a wrong picture.
    The second player already falls back to a software decoder.
  - The Media3 `FrameExtractor`: a new dependency, its player runs on the
    interface thread, and its source warns of crashes with hardware decoders.
  - A decoder written by hand: more code, and it would need its own file parsing
    to match the player.
- Consequences / constraints accepted:
  - Two decoders are open while a video is being scrubbed and until it changes.
    A Cap that prepares videos in advance must consider this.
  - Long 1080p videos on Device-A can still need more than half a second.
  - Video covers still come from the system.
  - The history, the comparison with iOS and possible improvements are in
    [`scrubbing.md`](scrubbing.md).

---

## ADR-A008: Playback rules of Cap A3 on Android

- Status: Accepted (2026-12-27)
- Commit/PR anchor: `d2dce4c` (pull request #7), `19e0133` (pull request #8),
  `a23f8b8`, `30771cf`; Decision 10: this commit
- Plain summary (owner reads this):
  This entry collects the playback rules that Cap A3 added and that are not in
  ADR-A004, ADR-A006 or ADR-A007. When Android stops a video, a play button
  appears and one tap resumes. Videos share sound politely with other apps.
  Files with real WMV content and one real AVI file are known exceptions for
  now.
- Context / what problem forced this:
  ADR-A004 settled how video is drawn. Building the real feed raised questions
  that iOS does not have: other apps can take the sound away, a phone can
  report the lift of a finger late, and setting a new picture can block the
  interface thread.
- Decision (what was chosen):
  1. **Player thread.** The player runs on its own thread. The state of the
     current video stays on the interface thread. Setting a new texture had
     blocked the interface thread for up to 117 ms in Cap A1.
  2. **Picture kept in the background.** From Android 11 the texture uses the
     manual lifecycle, so the last frame stays while the app is in the
     background. Memory is checked in Cap A8.
  3. **Loading again starts over.** Loading a video that is already loaded
     prepares it from the start, so an old frame never flashes. A second
     request while it is still loading joins the first.
  4. **Error after the video was ready.** The place is remembered. If the video
     was playing, the play button appears. The next play, or the return to the
     app, prepares the video once more at that place. If that fails too, the
     play button appears again and WakeTok does not retry by itself.
  5. **Stopped by the system.** When another app takes the sound, headphones are
     unplugged, a mobile phone call blocks sound or an error stops playback,
     Dart records a user pause and shows the play button. One tap resumes. For
     audio focus, unplugged headphones and phone calls, the notice is sent at
     most once for each play.
  6. **Sound.** Audio focus is taken only when Mute is off and the video has an
     audio track. Otherwise other apps keep playing. Short interruptions resume
     by themselves. Navigation prompts lower the volume and do not pause.
  7. **Return after another app started playing.** WakeTok shows the play
     button instead of taking the sound back.
  8. **Phone calls.** A video with sound does not start, and stops if unmuted,
     during a mobile phone call. Internet calls are not checked: another app can
     leave that state on by mistake, and videos would then never play.
  9. **Late lift.** When the phone reports the lift 40 to 150 ms after the last
     movement, the swipe speed is worked out again from the recorded movement
     (`preservesDelayedReleaseVelocity`). iOS keeps the Flutter behaviour.
  10. **Old video formats (debt A-001).** No new library in this version. The
      files stay in the feed. They are not hidden, not skipped and not refused
      by file name: the player tries every file.
      - **Content decides, not the name.** The owner found one file named WMV and
        two named AVI (4.21 GB and 1.20 GB) that play in full. The media library
        lists files of exactly these two sizes as MP4, so they are most likely
        MP4 files with an old file name.
      - **WMV:** the device survey lists nine videos with WMV content on
        Device-B. Media3 has no parser for them. They do not play and show the
        message with Retry.
      - **AVI:** the survey lists one video with AVI content, of 1.46 GB. It
        stops at 1:27:43 of 1:58:19, in playback and in previews, while the
        progress bar goes on. The owner accepts this defect for this version.
        Most likely the file has several sections, and Media3 1.11.2 reads only
        the first. The file itself was not inspected.
      - **Comparison:** the owner opened such files in the gallery app of
        Device-B on 2026-12-27. Every one that played there also played in
        WakeTok. The WMV files that fail in WakeTok fail there too, and the real
        AVI file does not open there.
- Changes to earlier decisions:
  - **ADR-040:** on iOS a system interruption does not change what the user
    wants. Decision 5 above differs, on Android only. Short interruptions are
    not affected.
- Rejected alternatives (why not):
  - The system `MediaPlayer` for WMV: Android itself ships no parser for this
    file type, and the gallery app of Device-B cannot play these files. It would
    also need a second set of playback, sound, seeking and preview code.
  - LibVLC: the same second set of code, and a larger package. The size was not
    measured.
  - NextLib, which reads files with FFmpeg: it can read WMV and AVI files and
    decodes WMV 8 (`wmv2`) since December 2026, but not WMV 7 or WMV 9. Its
    licence is GPL 3, which does not fit the WakeTok licence.
  - Converting files on the phone: slow, needs space and also needs FFmpeg.
  - Replacing only the AVI parser: `Media3Avi` (MIT licence) supports AVI files
    with several sections and keeps the current player. It is the first thing to
    try if real AVI files matter more. Not now: only one such file is known,
    its last change was in July 2025 for Media3 1.7.1, and it was not tested
    with 1.11.2.
- Consequences / constraints accepted:
  - Unplugged headphones, short interruptions and phone calls are covered by
    unit tests, not by a phone check.
  - A video that cannot play keeps its place in the feed with a message and
    Retry.

---

## ADR-A009: Folder sources and system albums on Android

- Status: Accepted (2026-12-27)
- Commit/PR anchor: `ac97030` (pull request #11), `b586321` (pull request #12),
  `e0a6fb8`, `97ae630` (pull request #13), `81f54df` (pull request #14),
  `c94a5fa` (pull request #15)
- Plain summary (owner reads this):
  Every folder with photos or videos can be used to build a pool. A folder
  shows the folder it is in, and an SD card is marked. System Albums holds only
  groups that can be recognised in the same way on every phone. New photos
  appear after switching source, without restarting the app.
- Context / what problem forced this:
  An Android album is a real folder. Folders can share a name, be renamed, or
  disappear with an SD card. Android has no list of system albums like the one
  in PhotoKit, and no reliable mark for what the user shot with the camera.
- Decision (what was chosen):
  1. **Create leaves nothing out.** Every folder with at least one photo or
     video in the media library is listed in My Albums, on internal storage and
     on an SD card, sorted by name. A folder that belongs to Screenshots or
     Screen Recordings is shown only there, so each folder appears once. Saved
     pools that use such a folder keep working.
  2. **System Albums holds only what can be recognised.** Android has its own
     list, separate from the iOS list, in this order: Favourites (from Android
     11, added in Cap A6, not shown until then), Screenshots, Videos, Screen
     Recordings.
     - The whole folder name must be a standard name. Case, spaces and the
       signs `_`, `-` and `.` do not matter. A folder that the user named, such
       as `Old Phone Screenshots`, stays in My Albums.
     - The folder must also be directly in a folder that systems use for it. The
       same name elsewhere is treated as the user's own folder.
     - Screenshots: "screenshot" or "screenshots", in `Pictures` or `DCIM`.
     - Screen Recordings: "screenrecord", "screenrecording" or "screenrecorder",
       also as a plural, in `Movies`, `DCIM` or `Pictures`; and videos directly
       in `Movies` with the file name that Android's own recorder uses.
     - The rules use general conventions only, never a phone model or maker. An
       album that is not recognised or is empty is hidden. Its folder is still
       in My Albums.
  3. **No Camera album.** Other apps also save downloaded videos to
     `DCIM/Camera`. On both test devices nearly all videos there have no capture
     time. The folder stays in My Albums.
  4. **Names.** The folder name comes first, then the folder it is in, one level
     only: `Trips / Pictures`. A folder on an SD card ends with ` - SD card`. A
     top-level folder shows only its name. Files directly in the root of a
     storage show as `Internal storage` or `SD card`. System Albums have no
     addition.
  5. **Missing sources.** A renamed, moved or deleted folder shows `Not found`.
     A folder on a removed card shows `SD card not available`. The other sources
     of the pool keep working. When the old path returns, the source works
     again. WakeTok does not guess a new folder. Folder names are remembered in
     preferences; the database does not change.
  6. **SD card removed while browsing.** The current round is not interrupted.
     Its items show as unavailable and are gone in the next round. A query
     leaves out a card that disappears and reports every other error.
  7. **New items without a restart.** Before a new round, Android compares the
     state of the media library with the last one and drops cached sources when
     it changed. A new round starts with switching source, opening a pool again,
     Retry or an app start. It does not start at the end of a feed or by tapping
     the pool that is already open.
     - From Android 11 the state is the version and generation number of the
       media library for each storage.
     - Android 10 has no generation number, so a checksum over all items is
       used.
  8. **Own contract, off the interface thread.** Folders have their own
     Android-only Pigeon API, `AndroidFolderApi`. All its methods are
     asynchronous and the queries run in the background. This settles the open
     point in ADR-A005: Android no longer calls the synchronous
     `listAssetSources` of the shared contract. The handwritten Swift code did
     not change.
- Changes to earlier decisions:
  - **ADR-A001:** Decision 4 named Videos, Camera, Screenshots and Favourites as
    the only system groups. Camera is removed and Screen Recordings is added.
  - **ADR-045 and ADR-048:** on iOS a cached source stays until the app ends or
    WakeTok changes the album, and changes made outside the app may need a
    restart. Decision 7 above differs, on Android only.
- Rejected alternatives (why not):
  - The whole `DCIM` folder as Camera: some makers also keep screenshots and
    recordings there, and other apps create folders in it.
  - Removing repeated sources only from the list shown for a pool: the pool
    would still store both and the list would not show what the user chose.
  - Matching every name that contains "screenshot": on Device-B this also took
    an old archive that the owner had named, and Create looked repeated.
  - Showing the parent only for folders with the same name: a name would change
    when another folder appears.
  - Showing the whole path: too technical and too long.
  - Matching a renamed folder by its content: it can pick the wrong folder.
  - Watching the media library all the time: more code, and a feed must not
    change while the user is in it.
- Consequences / constraints accepted:
  - The order of name and parent is the reverse of a file path.
  - With two standard screenshot folders, one of them cannot be chosen alone. A
    folder that the user creates with the same name in `Pictures` or `DCIM`
    cannot be told apart from the system's and is joined with it.
  - A top-level folder named like a system album, for example `Videos`, looks
    the same in the list of selected sources.
  - Removing a card and renaming a folder are covered by unit tests, not by a
    phone check (owner's decision).
  - Listing 61 folders with about 9,000 items took at most 335 ms on Device-B.
    The state check took at most 76 ms on Device-A and 50 ms on Device-B.

---

## ADR-A010: Include Reset the current list (iOS Cap 38) in Android V1

- Status: Accepted (2026-12-29)
- Commit/PR anchor: docs-only decision, no code; this commit
- Plain summary (owner reads this):
  Android V1 includes the "Reset the current list" button from iOS Cap 38. It
  is the only exception to freezing Android V1 at `c5406d5`; all other iOS V2
  features stay out.
- Context / what problem forced this:
  ADR-A001 Decision 1 froze the Android V1 feature scope at `c5406d5` (iOS Caps
  1 to 37) and excluded iOS V2 and later. On `main`, iOS Cap 38 will add a
  "Reset the current list" button to the right of the Browse Order title in the
  order half-sheet: it reads the media library again, rebuilds the current list
  in the active order, and starts from the first item. The implementation will
  live in shared `lib/` code, so merging `main` into `android` will bring it to
  Android automatically.
- Decision (what was chosen):
  1. **Single exception to ADR-A001 Decision 1.** Android V1 includes iOS Cap
     38 ("Reset the current list").
  2. **Other iOS V2 features stay out.** No other iOS V2 work (including
     listening to videos in the background, iOS Caps 39 to 42) is in scope for
     Android V1.
  3. **Verification in Cap A7.** Once iOS Cap 38 is finished on `main` and
     merged into `android`, Cap A7 verifies on a real device that a newly added
     video appears after a reset, both in a folder source and in a system
     album, and checks SD card removal, partial access and system Back.
- Rejected alternatives (why not):
  - **Hide or disable the button on Android.** Because the feature is in shared
    `lib/` and useful on Android as well, adding an Android-only capability
    flag just to turn it off would add platform-specific branching without
    user benefit.
- Consequences / constraints accepted:
  - Android V1 gains a useful shared capability with no extra platform-gating
    code.
  - Cap A7 depends on iOS Cap 38 being completed and merged from `main` into
    `android` before that part of Cap A7 can be verified.
  - Folder sources query the media library each time. System albums use the
    folder catalogue, which is read again when the library state changes. No
    Android-specific cache change is expected; Cap A7 confirms this.

---

## ADR-A011: Moving and permanently deleting files on Android

- Status: Accepted (2026-12-30); Decision 9 partially amended by ADR-A013 (2026-12-31)
- Commit/PR anchor: experiment `360fa3e` on `android-poc-a5`, not merged; report
  `docs/android/poc/cap-a5-data-safety.md`; this commit
- Plain summary (owner reads this):
  Moving a photo or video puts the same file in another folder. If that needs a
  copy, the original is deleted only after the copy has been checked in full. If
  anything is uncertain, both files stay. Delete is permanent and always asks
  first in the app.
- Context / what problem forced this:
  ADR-A001 makes Add to Album a move and delete permanent, so a mistake can lose
  a file. Android 10 and 11 have different rules for writing. Cap A5.0 tested
  them on emulators and on both phones before any production code was written.
- Decision (what was chosen):
  1. **Targets.** Only folders that can take the current item are listed.
     - Android 11: folders under `DCIM` and `Pictures`, for videos also
       `Movies`, and every folder that already holds an item of the same kind.
     - Android 10: every folder with photos or videos on internal storage.
     - Screenshots and Screen Recordings folders are listed like any other, so an
       item can be moved out and back.
  2. **Within one storage.** Android 11 lets the media library move the file.
     Android 10 uses legacy storage and changes the path itself, after reserving
     the name with a new empty file, so no file is replaced. The identifier stays
     the same.
  3. **By copying.** Used between storages, and within one storage when the
     target allows only new files. In this order: check the space and the
     unredacted original, ask once in the system dialog, copy to a pending file,
     read the whole copy back and compare it, publish it, check that the original
     has not changed, delete it, check that it is gone.
     - The user can cancel until the copy is published.
     - After publishing, any doubt or error keeps both files and tells the user.
     - After a restart only unpublished temporary files are removed. A published
       file is never deleted automatically.
  4. **Results are checked again.** A success reported by the system is not
     enough. An item leaves the queue only when its file and its entry are gone.
  5. **What stays the same.** Content, location, capture time and favourite mark.
     The modified time may differ by up to two seconds after a copy, because of
     the SD card. The name stays, except for a number when the name is taken.
  6. **Permanent delete.** The app asks first on both systems. Android 11 then
     shows its own delete dialog. Android 10 shows none, so the app's question is
     the only protection.
  7. **Long copies.** No background service. The screen stays on and the user is
     asked to keep WakeTok open.
  8. **File path in the "…" half-sheet, Android only.** Above File name, with the
     title `File path`: the storage and the folder, for example
     `Internal storage/Pictures/Trips`, always shown in full.
  9. **Test lock.** Until A5.5 passes, debug and profile builds refuse to change
     any file that existed when the lock was set. Removing the lock is a separate
     commit with its own approval. No milestone is merged into `main` before that.
- Changes to earlier decisions:
  - **ADR-A002, Decision 7:** the system dialog comes before the copy, not after
    it. A refusal then costs nothing, and no second dialog appears at the end.
    The other checks stay.
  - **ADR-079:** the half-sheet has one more item on Android. iOS does not change.
- Rejected alternatives (why not):
  - Asking after the copy: the user waits for a long copy and can then still
    refuse, which leaves two files.
  - Android 10 through the media library: videos could only go to `DCIM` and
    `Movies`.
  - Listing every folder and showing an error afterwards.
  - Continuing an interrupted copy automatically: more complex, and the user may
    have changed either file.
- Consequences / constraints accepted:
  - Some folders are missing from the list for a photo or a video.
  - A copy needs free space for a second file and reads the file twice.
  - An installed earlier version may ask for the storage permission once more.
    No release exists yet, so only the owner's phones are affected.
  - The media library may take a few seconds to list a new file completely.
  - Android 12 and later were not tested. Cap A8 checks them on emulators.

---

## ADR-A012: File names keep their extension on Android

- Status: Accepted (2026-12-30)
- Commit/PR anchor: `abb7e95`
- Plain summary (owner reads this):
  On Android the "…" half-sheet shows the whole file name with its extension,
  for example `IMG_1234.jpg`. The iPhone app still leaves the extension out.
- Context / what problem forced this:
  ADR-079 removes the extension because the iOS Photos info page shows the name
  without it. Android has no such habit: file managers show the whole name, and
  the half-sheet also shows the folder of the file (ADR-A011).
- Decision (what was chosen):
  1. **Whole name.** `requestPresentationFileName` returns the name that the
     media library has, unchanged. An empty name is null and shows as "—".
  2. **Shown in full.** A long name wraps and is not cut off, because the
     extension is at the end. This is a change in shared code for Android only
     and comes with the shared pull request of A5.2. Until then a long name ends
     with an ellipsis.
  3. **Same rule after a move.** When a move changes the name, the new name in
     the message also has its extension.
- Changes to earlier decisions:
  - **ADR-079, Decisions 2 and 8:** the extension rule and the single line do
    not apply on Android. iOS does not change.
- Rejected alternatives (why not):
  - The iOS rule on Android: hides a part of the name that Android users see
    everywhere else, and two files that differ only in the extension look the
    same.
- Consequences / constraints accepted:
  - The two platforms show different text for the same kind of file.
  - The comments in the shared contract still say "without its extension" until
    A5.2 corrects them.

---

## ADR-A013: Moving within one storage, permanent delete, and the test lock in every build

- Status: Accepted (2026-12-31)
- Commit/PR anchor: move `e0760a6` (shared) and `b484530` (Kotlin); delete
  `4fc610e` (shared) and `641f35a` (Kotlin)
- Plain summary (owner reads this):
  A photo or video can be moved to another folder on the same storage, or
  deleted permanently. WakeTok checks the result itself. If it cannot be sure
  that the file is gone, it says that deleting failed and keeps the item. Until
  Cap A5 is finished, every build protects the files that were on the phone
  before the lock was set. Browsing still needs only the read permission.
- Context / what problem forced this:
  A5.2 and A5.3 are the first production code that changes files. ADR-A011
  named only debug and profile builds for the test lock, and it did not say when the lock
  is set, when the new permissions are asked for or what happens after an
  interruption.
- Decision (what was chosen):
  1. **Lock in every build type.** Release builds have it too, until its removal
     is approved in A5.5.
  2. **Set automatically.** The lock is set once, as soon as full photo access
     is there. Until then every move and delete is refused. If its record is missing or
     damaged, or the media library was rebuilt, everything that exists at that
     moment is locked again. An SD card that was not inserted when the lock was
     set stays locked. The exception for a folder named `WakeTokTest` in the
     A5.0 experiment is gone: every file that existed before the lock is
     protected, in any folder.
  3. **Permissions.** On Android 10 the write permission and, up to Android 12,
     the media location permission are asked for together with the read
     permission. Whether the user can browse depends on the read permission
     only. On Android 10 a missing write or location permission is asked
     for once more before a move or a delete; only the write permission is
     required. From Android 13 the location permission is asked for when a
     copy needs it (A5.4).
  4. **Interrupted moves.** They are completed at the next start or before the
     next move. No file is deleted, except an empty file that WakeTok itself
     created to hold a name. If completing fails, it is tried again at the next
     start and before the next move. If that also fails, the record is dropped,
     so later moves are not blocked.
  5. **The target must exist.** It is checked in the media library and on the
     storage right before the move, because Android 11 would create a missing
     folder.
  6. **Permanent delete.**
     - The item is fixed when the button is tapped. A change of the current item
       afterwards cannot make WakeTok delete or remove another one.
     - What the system reports does not decide the result. The delete succeeded
       only when the storage is present and both the file and its entry are gone.
       A removed SD card therefore counts as a failure, not as a delete.
     - Any other result keeps the item in the list. A delete is never repeated
       automatically.
     - On Android 10, when only the entry is gone, the file is scanned again so
       that it is shown again.
     - Nothing is recorded for an interrupted delete, because there is nothing to
       finish.
     - The system dialog on Android 11 ignores Back and a tap outside. WakeTok
       does not work around it.
  7. **Shared code of Cap A5 stays on `android`.** It is not sent to `main` as
     separate pull requests while the Mac works on Listen mode. It reaches
     `main` with the Cap A5 milestone. `main` is merged into `android` after
     every step.
- Changes to earlier decisions:
  - **ADR-A011, Decision 9:** the lock covers every build type, not only debug
    and profile.
  - **ADR-A002, Consequences:** Decision 7 above is an exception for Cap A5 only.
- Rejected alternatives (why not):
  - A release build without the lock: a mistake in the build type would remove
    the protection.
  - Asking for every permission at the first move: a second system dialog for
    every new user.
- Consequences / constraints accepted:
  - Files that existed before the lock cannot be moved or deleted until A5.5.
  - A5.2 and A5.3 were checked on emulators only. Both phones are checked once,
    after A5.4 and before the lock is removed.
  - On Android 10, if completing an interrupted move keeps failing, the file is
    intact in the target folder but may not be shown until the system scans the
    storage again.
  - iOS is checked against the shared code only at the milestone.
