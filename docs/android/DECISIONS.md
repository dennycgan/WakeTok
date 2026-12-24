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

- Status: Accepted (2026-12-24)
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

- Status: Proposed
- Commit/PR anchor: to be filled when the Cap A2 code lands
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
