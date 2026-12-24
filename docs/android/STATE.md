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
- Application id: `com.dennycgan.waketok`.
- Test devices: Device-B (Android 11, first priority) and Device-A
  (Android 10).
- Native Android code: none yet. `android/` is the generated Flutter scaffold,
  so the app cannot get past the photo permission check.
- Test baseline at `c5406d5`: full `flutter test`, 1385 passed, 0 failed.
- Distribution: signed APK on GitHub Releases.

## Capability Roadmap (top to bottom = execution order)
- [ ] Cap A0: Build settings, guards, CI and read-only device survey
      <-- YOU ARE HERE (not started; waiting for owner confirmation)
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
None. Cap A0 phases are added after the owner approves its design.

## Now working on
- Goal: none. Preparation documents only.
- Next step: owner confirms the scope and approves the Cap A0 design.

## Contract pointers
- Pigeon source: `pigeon/waketok_platform_apis.dart` (generates Dart and Swift;
  Kotlin output is added in Cap A2).
- Architecture tests: `test/architecture/`.

## Do NOT touch
- `ios/`, `docs/STATE.md`, `docs/DECISIONS.md` and `docs/PHASE_HISTORY.md`,
  unless the owner approves a specific change.

## Known debt / intentionally deferred
| ID | Status | Capability | Logged | Item | Reason | Picks it up | Related ADR |
|---|---|---|---|---|---|---|---|
