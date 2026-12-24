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
