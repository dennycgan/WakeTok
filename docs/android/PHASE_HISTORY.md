# WakeTok Android: Phase History

Append-only archive of completed Android capability phase snapshots.
Each entry is appended in the docs commit of the capability's final phase.
Never edit past entries.

The iOS history is in [`docs/PHASE_HISTORY.md`](../PHASE_HISTORY.md).

---

## Cap A0 — Build settings, guards, CI and device survey — completed 2026-12-24

Contract: the Android project builds with the right settings, rules in ADR-A002
are enforced by tests on every push, and the content of both test devices is
known. No photo or video feature and no media permission is included.
Legend: [x] done  [~] in progress  [ ] todo

- [x] A0.1 Build settings: minSdk 29, separate debug and profile application
      ids, backup and device transfer off, release packaging blocked without
      release signing — work `3c894d9`
- [x] A0.2 Android guards and CI: package, device-model, dependency and
      manifest guards with failing samples, including a check of the merged
      release manifest; workflow for pushes to `android` — work `1683b75`,
      `ac6287b`
- [x] A0.3 Shared guard: no new platform checks in `lib/features/`; pull
      request #4 to `main` — work `e4af396`, `2b40105`
- [x] A0.4 Read-only device survey; report `docs/android/device-survey.md`
      — docs `0a6b757`
- [x] A0.5 Close-out: the debug build installs, opens and uninstalls on
      Device-A and Device-B without affecting other apps. It stops at an error
      line, as expected, because the Android permission code starts in Cap A2.
      The planned sample list for Cap A1 was dropped: Cap A1 was simplified
      and does not need one.

Tests at close-out: full `flutter test`, 1396 passed; Android unit tests, 50
passed.
Docs close-out (STATE, PHASE_HISTORY and DECISIONS): this commit.
Related ADR: ADR-A003 Accepted.
Known debt during Cap A0: no rows added.

---

## Cap A1 — Proof of concept for playback and swiping — completed 2026-12-24

Contract: decide whether a Flutter feed with native Android video is fast and
stable enough on Device-B. Experiment code stays on `android-poc-a1` and is not
merged.
Legend: [x] done  [~] in progress  [ ] todo

- [x] A1.1 Test page: vertical feed of the phone's own photos and videos, one
      ExoPlayer drawn into a Flutter texture, and a simple log of first-frame
      times and results — work `7d13174`, docs `e6f8a8a`
- [x] A1.2 Owner accepted Device-B; Device-A works. Slower starts from the SD
      card are accepted. The memory check was changed from a long test to a
      design check, with long scrolling left to Cap A8.

Tests on the experiment branch: full `flutter test`, 1407 passed; Android unit
tests, 50 passed.
Report: `docs/android/poc/cap-a1-playback.md`.
Docs close-out (STATE, PHASE_HISTORY and DECISIONS): this commit.
Related ADR: ADR-A004 Accepted.
Known debt during Cap A1: no rows added.

---

## Cap A2 — Contracts, capabilities, permissions, All / Photos / Videos — completed 2026-12-25

Contract: Android can complete photo access and read the correct All, Photos
and Videos counts. Platform differences are injected at app start. Pictures
and playback are not included.
Legend: [x] done  [~] in progress  [ ] todo

- [x] A2.1 Pigeon: generate Kotlin and add the Android platform API —
      work `9893e78`, pull request #5.
- [x] A2.2 Kotlin: permissions, media library queries and API
      implementation — work `8cf4b4b`. Device-A and Device-B accepted.
- [x] A2.3 Dart: capability injection, authorisation flow and copy —
      work `47536f1` and `292d8b0`, pull request #6. Device-A and
      Device-B accepted.
- [x] A2.4 Mac check of pull request #5 and pull request #6 on 2026-12-25:
      regeneration left no diff, and two iPhones and one Chinese simulator
      all passed.

Tests at close-out: full `flutter test`, 1424 passed; Android unit tests, 76
passed.
Docs close-out (STATE, PHASE_HISTORY and DECISIONS): this commit.
Related ADR: ADR-A002 and ADR-A005 Accepted.
Known debt during Cap A2: no rows added.
