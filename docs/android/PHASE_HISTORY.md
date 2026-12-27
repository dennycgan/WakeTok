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

---

## Cap A3 — Browse, playback and gestures — completed 2026-12-27

Contract: photos and videos can be browsed and played on both test phones with
the iOS behaviour, except for the approved differences. Folder sources, moving
and deleting are not included.
Legend: [x] done  [~] in progress  [ ] todo

- [x] A3.1 Photos, media details and Back — work `1051d68`. Device-A and
      Device-B accepted.
- [x] A3.1b Swipe velocity (shared) — work `d2dce4c`, pull request #7.
      Device-A and Device-B accepted.
- [x] A3.2 Video surface and contract (shared) — work `19e0133`, pull request
      #8.
- [x] A3.3 Playback core — work `a23f8b8`. Device-A and Device-B accepted.
- [x] A3.4 Controls and sound — work `30771cf`. Device-A and Device-B accepted.
- [x] A3.4b Scrub release (shared) — work `e03f26e`, pull request #9. Device-A
      and Device-B accepted.
- [x] A3.4c Scrub preview test — experiment only, not committed. It led to
      A3.4d.
- [x] A3.4d Scrub previews from a second player — work `7d3762b`. Device-A and
      Device-B accepted.
- [x] A3.5 Acceptance and close-out. The owner accepted the Cap from the phone
      checks of each phase and from daily use, and waived a separate full
      checklist. Mac check of pull requests #7, #8 and #9 on 2026-12-27:
      regeneration left no diff, full `flutter test` passed (1479), and the
      check on two iPhones passed. ADR-040 now records the reason for the iOS release rule
      (`372d829` on `main`).

Not checked on a phone: video with rotation data in scrub previews, HDR,
unplugged headphones, short interruptions, phone calls, a feed with one item,
and the end-of-round message. Unit or widget tests cover the last five. Any
problem found in daily use is handled as a fix.

Measurements: first frame p90 on internal storage 441 ms on Device-A and 174 ms
on Device-B. Scrub previews: p50 282 ms on Device-A and 68 ms on Device-B.
Tests at close-out: full `flutter test`, 1479 passed; Android unit tests, 158
passed.
Docs close-out (STATE and PHASE_HISTORY): this commit. ADR-A008: `5182234` and
`6ab545d`.
Related ADR: ADR-A006, ADR-A007 and ADR-A008 Accepted.
Known debt during Cap A3: A-001 added.
