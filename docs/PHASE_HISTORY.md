# WakeTok — Phase History

Append-only archive of completed capability phase snapshots.
Each entry is appended in the docs commit (Commit 2) of the
capability's final phase. Never edit past entries.

---

## Project Bootstrap — completed 2026-07-28
- [x] 1.1 Reset docs/STATE.md + docs/DECISIONS.md to WakeTok skeletons
- [x] 1.2 Environment check: flutter --version + flutter doctor
- [x] 1.3 Scaffold: flutter create, preserve .gitignore, add pigeon/.gitkeep
- [x] 1.4 Smoke check: flutter analyze + launch on iOS simulator
- [x] 1.5 Root commit + push

Work commit sha: e41440e
Docs commit sha: f2c005e

## POC-04: Flutter Media Feed Architecture Gate — completed 2026-07-28

- [x] 2.1 Create isolated spike scaffold (lib/spikes/poc_04/, ios/Runner/Spikes/POC04/,
      pigeon/spikes/poc_04/, docs/poc/POC-04-notes.md; debug-only entry)
      — work: `ddbbf70`
- [x] 2.2 Spike Pigeon + Photos authorization + list device-local PHAssets
      — work: `ed6a7d1`
- [x] 2.3 Minimal mixed vertical feed (Fit; image temp file; AVPlayer PV; pool 1+1)
      — work: `b1b8fda`
- [x] 2.4 ≥100 mixed transitions; pool+tmp bounded (Probe 30/100); iPhone 13 Pro + 17
      — work: `2eb95f8`
- [x] 2.5 Profile measure on iPhone 13 Pro: first-frame PASS (p90=93 ms);
      hitch gate adjusted to **< 25 ms/s + no Severe Hang** (ADR-001);
      hand PV 13–19 everyday feel; Hitch Probe HN≈38 upper bound; Texture escape failed
      — work/measure notes: `5cc0b9d`, `2c9fb59`
- [x] 2.6 iCloud-only + Network Link Conditioner — **skipped**; deferred to
      Production Main Browse Screen / feed
      — work: (none)
- [x] 2.7 Record Conditional Pass in DECISIONS.md (ADR-001 Accepted)
      — docs: `f1ca720` (content), `6157b22` (Accepted + anchor);
        on `main` cherry-picks: `577b586`, `21abaf0`

Docs close-out (STATE + PHASE_HISTORY): `1d24c57`

## POC-03: Lock-screen continuous playback gate — completed 2026-07-28

- [x] 3.1 Create spike harness in lib/spikes/poc_03/ +
      ios/Runner/Spikes/POC03/; minimal AVQueuePlayer + AVAudioSession(.playback)
      setup; playback must not depend on Flutter Widget being alive
      — work: `8ec6c47`
- [x] 3.2 Verify clip-to-clip auto-advance on lock screen:
      pre-queue next AVPlayerItem; confirm audio gap is imperceptible
      or acceptable between segments
      — work: `e152181`
- [x] 3.3 Verify audio interruption and recovery
      (phone call, Siri, other audio apps; session re-activates on return)
      — work: `8b5ce36`
- [x] 3.4 Verify Control Center metadata (Now Playing info + transport controls)
      and AirPods play/pause/next
      — work: `d71723a`
- [x] 3.5 Verify process termination stops playback;
      next foreground launch can attempt SessionCheckpoint recovery
      — work: `9568f7b`
- [x] 3.6 Record go / no-go in DECISIONS.md
      (ADR-002 Conditional Pass Accepted; anchor `9568f7b`)
      — docs: `2b0538f`

Notes: `docs/poc/POC-03-notes.md`. Known debt → Production Background Audio
(WeChat/VoIP lock-home resume; iCloud interrupt; post-POC-09 physical-clip
queue verify).

## POC-09: Current Photos Representation Export Gate — completed 2026-07-29

- [x] 9.1 Spike harness + dual current/original probe + temp export;
      unedited smoke OK
      — work: `8fcac6c`
- [x] 9.2 Trim: export ≈ current; original longer; no silent original fallback
      — work: `ba72532`
- [x] 9.3 Slow-motion HFR: export duration matches Photos-displayed / PHAsset
      — work: `96e4a23`
- [x] 9.4 Default audio: track present + Play-export listen
      — work: `a4f2130`
- [x] 9.5 Subtitle scope: burned-in only; soft tracks out of scope (ADR-003)
      — docs (this close-out); no probe implementation
- [x] 9.6 Explicit failure: iCloud-only + network off → `inCloudUnavailable`
      (incl. 3164); controlGate ON; N1 local+OFF
      — work: `3883b8f`
- [x] 9.7 Record Pass (GO) in DECISIONS.md (ADR-004 Accepted; anchor `3883b8f`;
      ADR-003 Accepted same packaging)
      — docs: (this close-out commit)

Notes: `docs/poc/POC-09-notes.md`. Deferred (do not overturn Pass): slo-mo
pitch/frame-rate → Physical Clip Export Core; multi-audio UX → POC-07;
soft-sub → ADR-003 out of scope.

## App Foundation — completed 2026-07-30

- [x] 4.1 Add flutter_localizations + intl; configure gen_l10n;
      create app_en.arb (template) and app_zh_Hans.arb with one smoke
      key each; l10n.yaml sets untranslated-messages-file as the zh
      translation backlog mechanism (kickoff ADR-U §5);
      verify generated l10n.dart compiles
      (work: a73a8a3; base app_zh.arb matches zh_Hans "Localization OK"
      for Flutter gen_l10n fallback only)
      — work: `a73a8a3`
- [x] 4.2 Define shared Result<T, AppError> and AppError enum 1:1 with
      kickoff Data Contract codes plus unknown; Result combinator tests;
      native error mapping spec (R1–R6); ADR-008 Dart half
      — work: `6c1eed3`
- [x] 4.3 Production Pigeon baseline: PhotoLibraryApi + PlaybackApi
      (empty stubs); ErrorCode 1:1 AppError + mapping + exhaustive tests;
      PlaybackApi encodes ADR-006 ownership / plan / surface / restore
      vocabulary; ClipExportApi deferred; ADR-008 wire re-anchor
      — work: `e23a94b`
- [x] 4.4 Wire l10n into MaterialApp with localeListResolutionCallback:
      first preferred locale only; languageCode zh → zh-Hans (incl.
      zh-Hant); otherwise English (ADR-U §10); manual preference deferred
      to Settings; device smoke en / zh-Hans / zh-Hant→zh-Hans PASS
      — work: `473b859`

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Known debt carried forward: iOS 18 simulator smoke → Final hardening
(ADR-007); Localization Inventory → Settings and localisation completion
(kickoff ADR-U).

## iOS Photos permission, Library access, iCloud asset state — completed 2026-08-01

- [x] 5.1 Theme token baseline: lib/core/theme semantic Light/Dark tokens
      (surface / background / onSurface / accent-provisional /
      feed-background minimal set), ThemeData wired in MaterialApp,
      provisional accent; existing screens render in both modes;
      token-only styling starts here (ADR-009)
      — work `502d03a`
- [x] 5.2 Photos authorization domain + gateway: PhotoLibraryApi auth +
      presentLimitedLibraryPicker; Dart PhotosAccess + repository +
      gateway; Riverpod (ADR-010); Info.plist Usage PLACEHOLDER +
      PHPhotoLibraryPreventAutomaticLimitedAccessAlert = YES
      — work `a9443ae`
- [x] 5.3 Permission UI flows (en / zh-Hans, tokens only): Request /
      Blocked / Limited banner; Library Totals Shell landing
      — work `4665705`
- [x] 5.4 Library access + iCloud asset state model: libraryTotals +
      fetchLibraryPage; domain catalog + availability; shared
      PHFetchOptions (ADR-011); shell real counts
      — work `a7cb28a` (availability KVC fix `ff2d610`)
- [x] 5.5 Real-device acceptance on iPhone 13 Pro: M1–M8 PASS (permission
      flows; totals exact match vs Photos Media Types; Light/Dark;
      en + zh-Hans); notes `docs/acceptance/cap5-5.5-notes.md`
      — acceptance fix `be74226` (limited-picker dismiss + resume refresh)

Docs close-out (STATE + PHASE_HISTORY + acceptance notes): (this commit)

Related ADRs: ADR-009, ADR-010, ADR-011. Known debt carried: typography
tokens → Main Browse; Usage Description PLACEHOLDER → TestFlight;
PHAssetResource KVC `locallyAvailable` → Final hardening.

## All / Photos / Videos built-in source resolution — completed 2026-08-02

- [x] 6.1 Contract lock (ADR-013): freeze built-in wire shape before Swift —
      `AssetSourceKind` rename/add (`userLibrary`→`entireLibrary`,
      `mediaTypePhotos`, `mediaTypeVideos`); `AssetSourceDto` fields
      (`estimatedCount` exact for built-ins, `AssetSourceAvailabilityDto`,
      `canAddContent=false`); `listAssetSources` stays synchronous;
      `resolveSource` keeps full-list DTO (D1=A); Ordering = creationDate
      descending via shared `makeLibraryFetchOptions` (D2=A, no new PoC);
      Option A reference pairs + round-trip
      (`AssetSourceDto.sourceIdentifier` from list ==
      `SourceReferenceDto.sourceIdentifier` into resolve; only
      `all`/`photos`/`videos`); pair mismatch → `assetUnavailable`;
      D5 All-only quantile sampling via `fetchLibraryPage(cursor:q,
      pageSize:1)` + id alignment; iCloud sample reuses ADR-011 KVC only;
      year-span N owner-supplied before 6.5 (placeholder N=3); debug/smoke
      UI only (D3); list returns only three built-ins (D4); minimal domain
      AssetSource built-in kinds (D6). Design-freeze only (no Pigeon/Swift
      in 6.1).
      — work `3941283`
- [x] 6.2 Pigeon regen + Swift host: expand kind/DTO/availability enum;
      implement `listAssetSources` (three built-ins, sync counts) and
      `resolveSource` (full id list, off-main enumeration, main-thread
      BinaryMessenger reply; shared PHFetchResult helpers matching
      `libraryTotals`); no device-local filter; host pair validation on
      the three legal (kind, id) pairs. Accept ~40k id bridge cost.
      — work `ce7b850`
- [x] 6.3 Dart domain + gateway + Riverpod (ADR-009/010): minimal
      built-in AssetSource types + repository under `lib/domain/source/`
      (separate from `domain/library`); composition-root wiring;
      features do not construct gateways. Architecture + localization
      guards green.
      — work `1d2eab4`
- [x] 6.4 Debug/smoke UI (extend library_smoke): switch All/Photos/Videos;
      resolved count vs `libraryTotals`; All-only date-quantile + id
      alignment tooling; built-in labels via ARB only (wire `displayName`
      not l10n); explicit negative path — pair mismatch →
      `assetUnavailable`. No product top-bar.
      — work `6be43d4`
- [x] 6.5 Real-device acceptance (iPhone 13 Pro + owner ~40k library):
      counts exact; full library incl. iCloud-only; All date-distribution
      sampling (N=3; epoch exclude; span = maxYear−minYear); ≥1
      `iCloudNotDownloaded`; M9 Limited subset list/resolve; notes under
      `docs/acceptance/cap6-6.5-notes.md`. Cap 6 capability close-out
      (STATE + PHASE_HISTORY; ADR-013 already Accepted at 6.2 docs).
      — acceptance on `c47f77d` (feature work through `6be43d4`)

Docs close-out (STATE + PHASE_HISTORY + acceptance notes): (this commit)

Related ADR: ADR-013. Known debt carried: Library Totals Shell raw
exception error row → Settings and localisation completion (ADR-012).

## Main Browse Screen and vertical Media Feed — completed 2026-08-06

- [x] 7.1 Contract freeze (ADR-014): Cap 7 slim feed model — ephemeral id
      queue from Cap 6 resolve only; Sequential + Manual (kickoff General/
      Mixed default Shuffle deferred until Endless Shuffle capability);
      chrome In/Out; Pools tab visible+disabled; tab switch resets to
      queue head; smoke demoted from default landing; Live Photo = static
      (+ optional LIVE badge). Freeze Severe Hang / hitch bar for 7.7:
      iPhone 13 Pro, **Instruments Profile** (same mode as ADR-001
      baselines; Release not mixed into the gate — optional Release notes
      only as a separate secondary dataset if owner later asks); mean hitch
      < 25 ms/s AND **zero** Severe Hang (hard gate; no Conditional Pass
      rewrite of ADR-001). **Retest surface must be full production chrome**
      (top All/Photos/Videos + disabled Pools tab + bottom bar shell) — not
      a bare PageView; POC-04 spike had no chrome, so hitch may regress once
      chrome is mounted. Design-freeze (no production feed code in 7.1).
      ADR-014: Accepted at Cap 7.2 work `66d8c96` (see DECISIONS).
      — docs `a6462ab`

- [x] 7.2 Theme tokens for feed chrome: typography scale tokens (ADR-009
      Known debt); feed scrim / on-media contrast tokens as needed; still
      `accentProvisional` (freeze in 7.8 only).
      — work `66d8c96`

- [x] 7.3 Playback + image pipeline (ADR-006): production foreground
      PlaybackApi path — PV attach/detach, bounded 1+1; image display
      request path; no Background Audio / Now Playing product scope.
      — work `07d10d6`

- [x] 7.4 Main Browse chrome shell: top All/Photos/Videos + Pools disabled
      (ARB Coming soon on-cell; no tap SnackBar); bottom NavigationBar
      (Browse active; Clips/Auto/Settings stub; explicit indicatorColor
      token); Main Browse = default post-auth landing; library_smoke
      debug-only via Settings; Limited banner kept.
      — work `4ee414c`

- [x] 7.5 Vertical Media Feed: PageView (or equivalent) over ephemeral
      queue; Manual swipe; wire resolve(All|Photos|Videos); pool/preheat
      bounds (ADR-P.5 spirit); architecture + localization guards green.
      — work `a4388ad`

- [x] 7.6 Source switch behavior: changing top tab rebuilds ephemeral
      queue from Cap 6 resolve and starts at queue head; no Pool model;
      no Session Continuity product rules; session-scoped successful
      resolve cache per built-in (ADR-014 Decision 5; process lifetime;
      failures uncached; “session” ≠ Consumption Session).
      — work `14f28d7`

- [x] 7.7 Real-device feed acceptance (iPhone 13 Pro, **Profile**): scroll
      real library; hitch < 25 ms/s AND no Severe Hang per 7.1 hard gate;
      notes under `docs/acceptance/`. Campaign recorded **FAIL** then
      **INVALIDATED as Profile gate** (errata: actual install was **Release**
      via `build`+`install --release`; tables retained as Release forensic
      only — `cap7-7.7-notes.md`). Hard bar unchanged. Fail path was
      suspended pending 7.7a (later **not** taken — 7.7a PASS).
      — docs `58b62d4` + errata `104d59d`

- [x] 7.7a Profile hard-gate retest: Videos×3 + All×3, **same V-hard** rules,
      **Profile only** (`flutter build ios --profile` +
      `flutter install --profile`). Doomscroll intensity credibility **yes**.
      **PASS** 2026-08-06 (Videos ≈0.29/0.89/0.98; All ≈2.7/8.2/1.9 ms/s;
      zero Severe Hang). Notes `cap7-7.7a-profile-retest-notes.md`.
      — docs `e4f662d`

- [x] 7.7b Severe Hang diagnosis — **N/A** (7.7a Profile PASS; diagnosis path
      not required). Notes left paused/cancelled:
      `cap7-7.7b-hang-diagnosis-notes.md`.

- [x] 7.7c Fix hang root cause — **N/A** (no 7.7b).

- [x] 7.7d Profile re-retest after fix — **N/A** (no 7.7c). ADR-015 **not**
      required on this PASS path.

- [x] 7.8 Accent freeze (last) + Cap 7 close-out: rename
      `accentProvisional` → `accent` (Light `#FC2555`, Dark `#FF6B8A`);
      add `brandGold` `#E0C590` (L==D); Loading spinners → `brandGold`;
      CTA / selected chrome → `accent`. Same docs commit: clear Profile
      Severe Hang / typography / final-accent Known debt rows; add Browse
      forced-dark + opaque top-bar debts (Media Info Overlay); ADR-009
      Consequences + ADR-014 cross-ref; STATE + PHASE_HISTORY. Portfolio
      Public scan remains owner-only. **Release hang** Known debt stays.
      — work `009f804`

Docs close-out (STATE + PHASE_HISTORY + ADR-009/014): (this commit)

Related ADRs: ADR-001, ADR-006, ADR-009, ADR-010, ADR-012, ADR-014.
Known debt carried: Release hang → Final hardening; Browse forced-dark +
opaque top bar → Media Info Overlay; Portfolio Private→Public scan
owner-only (eligibility met).

## Media Info Overlay, loading states, empty states,
POC-10 file-size semantics, optional best-effort Location Label
— completed 2026-08-10

- [x] 8.1 Contract freeze: Overlay four-row contract (row 4 omitted this
      Cap); POC-10 Tier policy (Tier 1 Unavailable; Tier 2 slot; enable
      3/4); immersive chrome scope Q2=B; progressive field updates;
      ADR-015 wide draft approved in chat (Accepted at 8.2 work `e058e32`)
- [x] 8.2 Immersive Browse chrome: forced-dark for Browse/Clips/Auto
      destinations; shared bottom bar always dark (even on Settings);
      Settings *pane* follows Appearance. Initial work `e058e32`
      (ADR-015). Revision `3c7aa1d` (ADR-016): transparent top + compact
      custom bar. Fix `9c05462` (ADR-017): bar always dark on Settings.
      Pays forced-dark + opaque-top Known debts.
- [x] 8.3 Presentation Metadata: Pigeon + gateway + domain; current-page
      only; two HostApi calls (`requestPresentationMetadata` then
      `requestPresentationFileSize`) for progressive fields
      (`creationDateMs?`, required `mediaKind` on success,
      `fileSizeBytes?`, `fileSizeSemantics?`); host Tier 3/4
      implemented. Work `79dc3bc`. Feature-layer FeedMediaRequestGate
      staleness discard + Overlay consumer landed in 8.5 (`f33c99e`).
- [x] 8.4 POC-10: device-confirm safe Tier 3/4 paths already in `79dc3bc`;
      M1–M6 PASS; M7 N/A (no RAW+JPEG in owner library); Browse hitch
      qualitative OK. Notes: docs/acceptance/cap8-8.4-poc10-notes.md
      (2026-08-09; M2/M3 follow-ups + ADR-018). Temporary debug probe
      discarded (never on `main`). No host fix at 8.4 close-out.
- [x] 8.5 Media Info Overlay UI: fixed-height rows 1–3; row 4 hidden when
      `locationLabel` empty (no geocode); progressive paint; ARB; Live
      label + still size (ADR-018 Tier 4); dual-gate sync via
      `FeedActivationCoordinator`; session Overlay cache + background
      refresh. Work `f33c99e`; docs ADR-018 `9b3fcb0`; session-cache
      regression `W-O-cache` with this close-out.
- [x] 8.6 Loading / Empty product polish: shared `_BrowseStatusPanel`;
      resolve vs per-page Keys; per-page loading spinner-only (D1);
      W-L1–W-L6 (Overlay independence on per-page iCloud/failed). Work
      `baccc62`. No Waiting for Media / Source Availability surfaces;
      no new ADR.
- [x] 8.7 Location deferral close-out: W-Loc1 (whitespace trim) + W-Loc2
      (feed Row2 exact + Row3 size fixture land; no Row4). Work `eb257c1`.
      No geocode; Known debt unchanged; no formal device notes; no new ADR.
- [x] 8.8 Real-device acceptance: H1/S1–S4/C1/S3-format PASS; A1 leave-video
      audio leak fixed (`9b0dc46`) + device retest PASS; W-O-prog. Notes:
      docs/acceptance/cap8-8.8-notes.md. Not a Cap 7.7a re-gate; no new ADR.
- [x] 8.9 Cap 8 close-out: STATE + PHASE_HISTORY; Location Known debt
      remains; forced-dark / opaque-top cleared at 8.2; cross-source
      playhead Known debt recorded (Session Continuity revisit).
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-015, ADR-016, ADR-017, ADR-018 (Live still size narrow-
supersedes ADR-015 Live dual-nil). Known debt carried: Location Label
(geocode deferred); same-asset cross-source playhead (Session Continuity);
file-size disclaimer copy. Forced-dark + opaque-top debts paid in 8.2.

## Live Photo rendering and static fallback (POC-08)
— completed 2026-08-11

- [x] 9.1 Contract freeze: Q1–Q7; LivePhotoApi + viewType; visible PV
      exclusivity; `PlaybackApi.clearPlaybackPool()` (Dart await before
      LivePhotoApi; host race guards; Live-activation-only clear — stills
      stay pause-only); Q7 unload PV→still; Known debt table rows not
      cleared; POC-08 Success Criteria locked (items 1–8; #5 observe
      iCloud download state changes in 9.7 notes without progress-copy
      UI; #8 plugin vs native — recorded rationale: no first-party
      PHLivePhotoView plugin; photo_manager-class packages expose
      still+paired video files for DIY VideoPlayer, not Photos-parity
      PHLivePhotoView lifecycle/mute/styles — self-built Pigeon+PV);
      ADR-019 drafted in chat; Accepted at Cap 9.2 work
      — docs `9a46306` (roadmap) / work `8920120`
- [x] 9.2 Native host: PHLivePhoto request + PHLivePhotoView factory;
      `clearPlaybackPool` + clear-in-flight guards; cancel/failure;
      Pigeon LivePhotoApi + clearPlaybackPool channels (D1=A);
      D3 gesture recognizer disabled; ADR-019 appended
      — work `8920120` (ADR anchor `98fe191`)
- [x] 9.3 Pigeon + gateway + domain (current-page only); composition root
      (channels already in 9.2; Dart LivePhotoRepository + LivePhotoGateway
      + clearPlaybackPool on PlaybackRepository; no Feed wiring)
      — work `72a3a04`
- [x] 9.4 Feed integration: Live current → await clear → play-once →
      Q7 still; leave/re-enter; Overlay/badge coexistence; F4
      feed-scoped `LiveHostOpSerial` + activation generation; host
      cancel/stop main-sync; no motion spinner (intentional interim —
      Q4=A spinner in 9.5, not Known debt)
      — work `db7a3e4`
- [x] 9.5 iCloud / failure: static-first + spinner-only; static fallback;
      no auto-skip (not Waiting for Media product surface); badge-adjacent
      preparing spinner; all `_livePreparing` writes via `gatedFlagUpdate`
      (L-S6 defensive seam `debugSetLivePreparing`)
      — work `6f386c2`
- [x] 9.6 Mute preference binding (default unmuted) + Playback Style
      matrix (POC-08 #4 / #7); re-apply shared mute after video pool
      rebuild (ADR-019 Consequences reminder); `sharedMuteProvider`;
      Live `setMute`+`startPlayback` in one `LiveHostOpSerial` op;
      video `setMute` before `play`; library_smoke debug toggle;
      Style observation template for 9.7
      — work `8fcd875`
- [x] 9.7 Device POC-08 acceptance (iPhone 13 floor + 17 compat; Profile;
      local + iCloud + weak net; Q7 switch feel; item #5: note observed
      iCloud download state changes during motion prepare; items 1–8
      gate); notes under docs/acceptance/; POC Result/Decision →
      ADR-019 close
      — notes `docs/acceptance/cap9-9.7-poc08-notes.md`; mute host
      persist mid-gate `474fb6a`; Style matrix filled; 17 P5–P7 N/A
      — docs `4ed013c`
- [x] 9.8 Cap 9 close-out: STATE Cap `[x]` + YOU ARE HERE + PHASE_HISTORY;
      Known debt: no table-row clears; UX-1/UX-2 from 9.7 retained
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-019 (Live Photo / clearPlaybackPool / POC-08 Result).
Known debt carried: UX-1 (brief visible spin-then-fail on offline/weak-net
iCloud Live prepare); UX-2 (LIVE badge + spinner → bottom-right). No Cap 9
table-row clears. Prior debts (Location, playhead, file-size disclaimer,
Release hang, Portfolio scan, etc.) unchanged.

## Asset Source and Source Pool Definition domain models
— completed 2026-08-11

- [x] 10.1 Contract freeze: D1–D9 / F1–F2; ADR-020 Proposed;
      GLOSSARY Cap 10 note; Out-of-scope locked
      — docs `c1692d8`
- [x] 10.2 Domain kinds + SourceReference: album/smartAlbum;
      built-in pairs kept; exhaustiveness arms; mapper untouched
      — work `00b52ad`; ADR-020 Accepted docs `73aa7b3`
- [x] 10.3 SourcePoolDefinition + PersistencePolicy + ADR-P
      (30 validate / 10 constant); Q1–Q3=A
      — work `894aef8`; docs `76add91`
- [x] 10.4 ItemOrderingPolicy.forKind (creationDateDescending /
      unspecified); ORD unit tests + architecture green
      — work `4fa2104`; docs `0e731c1`
- [x] 10.5 Cap close-out: STATE Cap `[x]` + YOU ARE HERE +
      PHASE_HISTORY; Phase Roadmap → Live Resolution placeholder
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-020 (Accepted, anchor `00b52ad`).
Known debt: no Cap 10 table-row adds or clears. Prior debts unchanged
(Location, playhead, file-size disclaimer, Release hang, UX-1/UX-2,
Portfolio scan, etc.).

## Live Resolution, Asset Source Availability,
Identity Coalescing, and Resolved Pool Snapshot
— completed 2026-08-12

- [x] 11.1 Contract freeze: owner Cap 11 review (D1–D6); ADR-021 Proposed
      (Limited list omits Album/Smart; sequential multi-source resolve;
      Album ordering = creationDateDescending); Out-of-scope locked
      — docs `8ebc1ec`
- [x] 11.2 Host list: User Album + Smart Album + Availability;
      open domain↔wire album/smartAlbum mapping; Limited: albums absent
      from list (ADR-K); `other` still throws
      — work `5179ac1`; device notes `cap11-11.2-notes.md`;
        ADR-021 Accepted docs `d4ed3ac`
- [x] 11.3 Host resolve: album/smartAlbum with creationDateDescending;
      Availability on resolve; Limited resolve → unauthorized
      — work `d1d01f0`; device notes `cap11-11.3-notes.md`;
        docs `5ff91ba`
- [x] 11.4 Domain: ResolvedPoolSnapshot + Identity Coalescing
      (first appearance) + sequential resolvePool(SPD); partial-source
      failure non-blocking (Glossary §16)
      — work `fd22ece`; unit tests SNAP-1…12; docs `7e5ba45`
- [x] 11.5 Composition / smoke-debug wiring (Main Browse unchanged, D4=A);
      architecture green
      — work `d76dbe3`; Photos+All smoke probe; main_browse ↛
        `resolve_pool.dart`; docs `e543424`
- [x] 11.6 Acceptance: unit tests + device multi-source coalesce
      (iPhone 13 floor + 17)
      — work `d76dbe3`; HEAD `e543424`; notes `cap11-11.6-notes.md`;
        docs `a294f82`
- [x] 11.7 Cap close-out: STATE Cap `[x]` + YOU ARE HERE +
      PHASE_HISTORY; Phase Roadmap → Session Queue placeholder
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-021 (Accepted, anchor `5179ac1`).
Known debt: no Cap 11 table-row adds or clears. Dual User Album overlap
deferred to Cap 14 (not a Known debt row). Prior debts unchanged
(Location, playhead, file-size disclaimer, Release hang, UX-1/UX-2,
Portfolio scan, etc.).

## Session Queue, Default Session Profile,
and stable Item Ordering Semantics
— completed 2026-08-12

- [x] 12.1 Contract freeze: owner review D1–D6=A; ADR-022 Proposed
      (derive ≠ apply; segmentIndex = resolve-time; OrderPolicy
      includes shuffle, builder refuses it); Out-of-scope locked
      — docs `a8aa831`
- [x] 12.2 Domain: OrderPolicy / AdvanceMode / RepeatPolicy +
      SessionConfiguration
      — work `87d7dce`; ADR-022 Accepted docs `5fdfede`
- [x] 12.3 Default Session Profile derivation
      (current pools always General/Mixed; Pure Clip reserved)
      — work `c516c19`; docs `6b5ecf2`
- [x] 12.4 Sequential Session Queue builder + ADR-M Sequential
      contract unit tests; shuffle branch documented refuse;
      acceptance: Mixed `deriveDefaultSessionProfile` output fed
      directly into `buildSessionQueue` must hit the documented
      refusal path (not covered by testing the two functions alone)
      — work `0f622a5`; docs `8eee755`
- [x] 12.5 Composition / smoke-debug only (Main Browse unchanged,
      D1=A); architecture guard main_browse ↛ build_session_queue;
      architecture green
      — work `1b4b8d9` (guard only; no smoke); docs `3ff004c`
- [x] 12.6 Acceptance: unit tests (no device PoC; D1=A);
      docs-only; verified at HEAD `3ff004c`; full `flutter test`
      PASS (+247); session CFG/DPR/SQ + architecture green;
      ADR-022 D1–D6 contract checklist PASS; no
      `docs/acceptance/cap12-12.6-notes.md` (unit-only — acceptance
      notes files are for device/manual evidence, not pure unit gates);
      Known debt unchanged
      — docs `894c74c`
- [x] 12.7 Cap close-out: STATE Cap `[x]` + YOU ARE HERE +
      PHASE_HISTORY; Phase Roadmap → Endless Shuffle placeholder
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-022 (Accepted, anchor `87d7dce`).
Known debt: no Cap 12 table-row adds or clears. Same-asset playhead
All↔Videos remains Cap 13 (not paid here). Prior debts unchanged
(Location, playhead, file-size disclaimer, Release hang, UX-1/UX-2,
Portfolio scan, etc.).

## Current-item iCloud media fetch, visual
preheating, and loading states
— completed 2026-08-18

- [x] 14.1 Contract freeze: ADR-025 Proposed (no Accepted date, no
      fake anchor); Capability Roadmap reorder; Parked Cap 13;
      Known debt Picks it up → Cap 14; Auto-play lookahead row renamed
- [x] 14.2 Host Layer 1: `requestPreview` (local still + video poster)
      + cancel (work `a980506`)
- [x] 14.3 Host Layer 2: current-item `requestDisplayAsset` /
      `requestPlayableVideo` may use network + cancel
      (work `92c3a60`; ADR-006 Status narrow supersede this docs
      commit)
- [x] 14.4 Feed three-layer UI + ARB; retire
      `mainBrowseFeedICloudOnly` (work `9bfc4c7`)
- [x] 14.4b First-launch cellular retry + failure-reason copy
      (work `8a827e4`); Overlay file-size refresh after Layer 2
      (work `43c984a`; Kafka same-page size PASS)
- [x] 14.4c Browse↔Settings keep-alive: unconditional IndexedStack
      Theme wrap (work `9eecc7e`; Kafka non-head still+video
      Settings round-trip PASS); resume activation latch;
      off-current `_startLoad` identity lock + neutral placeholder
- [x] 14.4d Video item loop + replay on return-to-ended
      (work `24dbb88` / ADR-026; Kafka: in-item loop, return-to-ended
      replay, mid-play seek preserve, dead-file preview reload,
      Live play-once; ADR-006 D4 background plan-end still no loop)
- [x] 14.4e Leave Browse resets queue (work `5658cf2` / ADR-027;
      Kafka: Settings/Clips leave → new Shuffle + index 0;
      AppLifecycle does not reset; APP-8/8b/8c)
- [x] 14.5 ±1 local-only visual preheat + cancel on leaving the window
      (work `e278f65`; Kafka: neighbour Layer 1 more often present;
      video neighbour poster / no audio; two-step skip does not
      cap-3-evict the current preview)
- [x] 14.6 Limited first-launch All: keep resolve-loading on successful
      empty + bounded re-resolve (3 extra attempts, 500/1000/2000 ms)
      (work `d32a309` + `b9c2d68`; Kafka Profile: grant Limited → All
      shows loading then content, not empty copy; resume during picker
      does not start All resolve; `requestAccess` complete restarts
      Browse)
- [x] 14.6b Item load chrome: LIVE badge + Layer 2 / Live-prepare
      spinner bottom-right (`_FeedCornerChrome`; display =
      `_layer2InFlight || _livePreparing` with same-setState handoff).
      Non-Live spinner uses a zero-width badge strut so vertical
      slot matches Live. Library resolve loading stays centered.
      Overlay `trailingInset` 123 (measured). Does not change 13.6
      risk (UI/presentation only; no Host request timing /
      concurrency / dedupe). Not Cap 15. Work `77afb23`; Kafka
      Profile PASS
- [x] 14.6c Default Fit (contain / resizeAspect / scaleAspectFit)
      + portrait-only (`Info.plist` + `SystemChrome`). Not the
      Fit/Fill/Crop rail. Work `d70fddf` / ADR-028; Kafka Profile
      PASS
- [x] 14.7 Cap 14 close-out docs: Cap 14 `[x]`; return YOU ARE HERE
      to Cap 13; 13.6 unblocked as executable at the unchanged
      V-hard bar; Instruments not run in 14.7
      (ADR-025 Accepted is the docs commit after 14.2, not 14.7)
      — docs (this commit)

Limited Access product chrome unmount (work `01a7611`, docs
`a2b54f9`) landed after 14.6b and is **not** a numbered Cap 14
phase. See Known debt: iOS Photos permission / Limited Access
product chrome unmounted from Main Browse.

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-025 (Accepted, anchor `a980506`); ADR-006 Status
narrow supersede (anchor `92c3a60`); ADR-026 (Accepted, anchor
`24dbb88`); ADR-027 (Accepted, anchor `5658cf2`); ADR-028
(Accepted, anchor `d70fddf`).
Known debt: Limited Access product chrome unmounted (`01a7611`);
iCloud video no Layer 1 poster (MVP-acceptable); Cap 15 Layer 1→2
handoff + duplicate Layer 2 rows unchanged. Do not rewrite 13.6
FAIL tables. Prior debts unchanged (Release hang, Location,
file-size disclaimer, UX-1, Portfolio scan, etc.).

## Cancel and dwell current-item Layer 2 fetch
— completed 2026-08-19

- [x] 16.1 Contract freeze: ADR-029 Proposed (no Accepted date, no
      fake anchor); Capability Roadmap insert; Parked Cap 13; Known
      debt Picks it up → Cap 16
      — docs: `07c63a3`
- [x] 16.2 Host `cancelInFlightPrepare` + Dart leave/dispose/leave
      Browse (#1+#4); `flutter test` including `test/architecture/`
      — work: `255656d`; docs (ADR-029 Accepted): `bcc6d3a`
- [x] 16.3 Plan ≠ download: `setPlaybackPlan` must not `prepareActive`;
      `load` completes on success/fail/cancel; feed drops
      `requestPlayableVideo` download; that API is duration-only
      (#2). Re-align `_layer2InFlight` with the new `load` completion
      — work: `22ece57`; docs: `3db80b1`
- [x] 16.4 Dart dwell N=500 ms (initial; still + video Layer 2);
      Retry / resume-failed bypass; neighbour promote and Endless
      first item do not; keep `_layer2InFlight` true during dwell
      — work: `26294f5`; docs (ADR-025 D2 timing note): `4845075`
- [x] 16.5 Device: storage replication + All/Videos hitch notes
      (bar unchanged; Endless round PASS; N=500 dwell-feel
      unverified). Cap 16 `[x]` does **not** require 13.6 PASS
      — docs: `68db7a5`; notes `docs/acceptance/cap16-16.5-notes.md`
- [x] 16.6 Cap close-out: YOU ARE HERE returns to Cap 13; 13.6
      still FAIL until retest (now executable). ADR-029 Accepted
      (16.2 docs, anchor `255656d`); ADR-025 D2 timing note landed
      with 16.4
      — docs (this commit)

WT16 throwaway probe logs were never committed; removed from the
working tree at close-out.

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-029 (Accepted, anchor `255656d`).
Known debt: product storage leak path paid; 13.6 hitch still FAIL
(`143f274`); Layer 1 miss centered spinner → Cap 15; do not rewrite
13.6 FAIL tables. Prior debts unchanged (Release hang, Location,
file-size disclaimer, UX-1, Portfolio scan, etc.).

## Endless Shuffle, Queue Stability, and Session Continuity
— completed 2026-08-19

- [x] 13.1 Contract freeze: owner review D1–D9=A; ADR-023 Proposed
      (Browse Shuffle product apply; slim ConsumptionSession;
      zero Checkpoint/SQLite; Manual Shuffle = full Snapshot;
      injectable Random + first≠last retry; playhead debt
      reclassified Accepted not bug-fix; tab = new Session;
      composition-seam guard update); Out-of-scope locked
      — docs `2fde80f`
- [x] 13.2 Domain: Endless Shuffle in `buildSessionQueue`
      (Fisher–Yates + round reshuffle + first≠last best-effort;
      injectable Random; Cap 12 UnsupportedError removed)
      — work `1d15caf`; docs (ADR-023 Accepted): `5733173`
- [x] 13.3 Domain: Queue Stability + in-session Continuity
      (rebuild mapping; slim ConsumptionSession; no
      SessionCheckpoint persistence)
      — work `7fa4aa4`; docs `bd1823d`
- [x] 13.4 Product apply: Main Browse Mixed → derive + Shuffle
      Queue; supersede ADR-014 Sequential product default via
      ADR-023; composition / guard update (D9=A)
      — work `aa03be8`; docs `dbd261e`
- [x] 13.5 Playhead debt reclassification (D6=A): Known debt row
      reworded Accepted behaviour — not a bug fix (D8=A: tab =
      new Session; cross-tab Continuity not in Cap 13); no
      PlaybackApiHost code change
      — docs `ccace05`
- [x] 13.6 Acceptance — closed under **ADR-030 §5** (everyday
      availability, owner 2026-08-19); **not** an Instruments
      numeric Pass. FAIL tables stay frozen
      (`docs/acceptance/cap13-13.6-notes.md`,
      `docs/acceptance/cap13-13.6-retest-notes.md`); they do
      **not** represent the current bar.
      Timeline while the old V-hard gate was still the closer:
      FAIL `96f081c` → 13.6b hang campaign stopped as
      inexecutable `5fcfdc8` → Profile retest FAIL `143f274` →
      close `162ed8e` (anchor fill `6a100c7`).
- [x] 13.8 Browse empty / failure feed + claim Endless gesture
      (opened after 13.6 blocked; does **not** close or relax
      13.6). Listed here in the order it ran, not renumbered
      ahead of 13.6.
      - [x] 13.8a claim the Endless last-page gesture already on
            `main` — work `afd2507`
      - [x] 13.8b mapped `unauthorized` / `unavailable` with empty
            coalesced ids now shows the resolve-failed panel +
            Retry instead of empty copy (**13.4 regression**) —
            work `1a4f316`
      - [x] 13.8c never cache an empty coalesced Snapshot
            (**Cap 13 scope expansion** — fixes pre-13.4 ADR-014
            D5 behaviour; not part of the 13.4 regression) —
            work `1a4f316`
      - [x] 13.8d Acceptance: APP-6/APP-7 + W-F4b/W-S1b and full
            `flutter test` green; device Kafka Profile Limited
            first-launch All → Photos/Videos → All has content
            **without force-quit** = PASS; `unauthorized` path
            unit-only by owner decision; no Instruments in 13.8
      - [x] 13.8e docs: ADR-024 + ADR-014 D5 cache-clause narrow
            supersede; 13.6 blocked reason; Known debt row for
            Limited first-launch All
            — docs `3c16c91`
- [x] 13.7 Cap close-out: STATE Cap `[x]` + PHASE_HISTORY;
      Phase Roadmap → Cap 15 placeholder (owner-approved phases
      later). Cap 14 and Cap 16 already `[x]`. Do not start Cap
      15 code. Layer 1 miss / black cover / swipe flash stay
      Known debt → Cap 15.
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-023 (Accepted, anchor `1d15caf`); ADR-024
(Accepted, anchor `1a4f316`); ADR-030 (Accepted, anchor
`162ed8e`).
Known debt: 13.6 closer is ADR-030 §5, not an Instruments Pass;
do not rewrite 13.6 FAIL tables. Layer 1 miss / iCloud no-poster /
swipe flash / duplicate Layer 2 → Cap 15. Prior debts unchanged
(Release hang, Location, file-size disclaimer, UX-1, Portfolio
scan, etc.).

## Feed swipe Layer 1→2 handoff polish and
duplicate current-item Layer 2 request
— completed 2026-08-24

- [x] 15.1 Device diagnosis probe — throwaway probe **never
      committed**; evidence `docs/acceptance/cap15-15.1-notes.md`
      (`c6a9ca3`). Kafka 2026-08-20 Debug. M3 A1 (stills + videos);
      M2 ≠ 1 so 15.4 is a real fix; Q2 no delay-before-show
- [x] 15.2 Contract freeze — ADR-031 **Proposed** (`c6a9ca3`; no
      Accepted date, no fake anchor). Diagnosis-before-contract
      recorded. Q1=A1 512×512; Q2=A no delay-before-show; Q3=A;
      Q5=B; 393 related-not-equivalent; 15.4 real fix; M1/M2 Debug
      limit; M3 order protocol not executed (index odd/even only).
      Peak-memory baseline is a **hard gate before 15.5**, not
      optional. Three-axis Cap 16 invariant (ADR-030 language).
      Non-goal: Limited banner remount
- [x] 15.3 Layer 1-miss chrome unified to `_FeedCornerChrome`
      (debt 399+398); **no** delay-before-show. Work `962b6d1`;
      ADR-031 Accepted in this docs commit (anchor `962b6d1`).
      UX-1 (402) incidental; owner judges at 15.8. Kafka device
      chrome PASS (miss corner; library loading still centered)
- [x] 15.4 Single current-item activation (debt 396) — **real
      fix** (M2 `preview_supersede` ≠ 1), not verify-only. Work
      `d532064`; join in-flight L1 on neighbour→current promote.
      Kafka 2026-08-20 Debug WT15 (uncommitted): M1+2 five
      `page_changed`, zero `preview_supersede`; M1 one
      `layer2_load_start` per become-current
- [x] 15.5 Still Layer 1→2 gapless handoff (debt 394 stills).
      Work `2f24593` (gapless `563f2d4`/`32d4d09` + sized decode
      `ResizeImagePolicy.fit`). Kafka Round 4 **PASS**: Fit flash
      none; aspect vs iOS Photos spot-check OK; no jetsam /
      force-quit / sustained climb. Memory not Round-3-systemic; do
      **not** bite ≈261. S2≈334 = pre-existing slow iCloud + gapless
      + preheat overlap (not a sized-decode regression) —
      `cap15-15.5-notes.md`. Keep 14.4d latch. Debt 394 **video**
      remains 15.7.
- [x] 15.6 Layer 1 local-hit A1: Host `previewTargetSize` **512×512**
      (debt 400; ADR-031 Q1=A1). Work `9eef9db`. Kafka Protocol B
      (Full vs Limited same 16 ids): Full 16/16 ok all ~120; Limited
      13×512-edge ok + 3 miss. **Inferred:** Full falls back to a
      fixed ~120 thumb tier; Limited searches by `targetSize` (no
      same fallback). 512 helps **Limited** hit-rate; Full never-black
      is largely independent of 512/1080. Debt 400 **open** (Limited
      residual miss = PhotoKit Limited + local-only; Host cannot
      invent pixels). Notes `cap15-15.6-notes.md`. Optional later:
      trial `deliveryMode = .fastFormat` (unvalidated).
- [x] 15.7 Video leave-current frame retention (debt 394 video
      peek-black); does not change the ADR-006 1+1 player /
      Platform View contract. Work `bb3d5e2` (2026-08-22). Keep
      `video`+poster kind on leave; poster stable Stack index 0;
      UiKitView only while current. Kafka Full/Limited: posted
      video peek shows Layer 1 (PASS). Limited video L1-miss N/A
      this session (does not close 400). Settle flash of previous
      video **with audio** = debt **393** (not 15.7).
- [x] 15.8 Device acceptance — ADR-030 §5 owner daily-use
      confirmation + per-debt before/after table (incl. 393 and
      UX-1 verdicts) + storage on the 16.5 protocol
      (explainable-as-watched) + peak-memory narrative per
      `cap15-15.5-notes.md` (qualitative; no MB hard bar). Kafka
      2026-08-22 Profile PASS — `cap15-15.8-notes.md`. Storage M7
      **qualitative only** (no numeric before/after this session —
      weaker than 16.5/15.1 protocol; see notes). 393/400 still
      open. 393 explore **paused** for 15.10.
- [x] 15.10 Session L2-ready skip Layer 1 on revisit — local /
      already-L2-completed items must not blur-first on second+
      become-current in the same Browse Session. **v1: revisit only**
      (no public PhotoKit pre-check — STATE Known debt
      `locallyAvailable` KVC). Work `62a5a2b`. Kafka 2026-08-22
      Profile PASS — `cap15-15.10-notes.md`. Cap 16 M7 PASS
      qualitative-only (no numeric re-record). ADR-025 narrow supersede
      (this docs commit). 393/400 still open. 393 explore **paused**
      (scope gap: peek phase — see notes §G).
- [x] 15.11 Shared PV transition guard (393 peek + settle) +
      handoff deadlocks — cover + transition mute; Host
      **ready-for-display** trust (ADR-032; attach-ack retained but not
      unwrap); 15.11b poster-hold / settle-on-target (cover vs audio
      split) / stale feed-index re-arm / `_layer2InFlight` generation
      clear. Design: `cap15-debt393-explore-scope.md`. Work `9d546f2`.
      Kafka + i17 Profile PASS — `cap15-15.11-notes.md`. Debt **393
      closed**. Debt **400** still open. iCloud load UX clue → Known
      debt (separate).
- [x] 15.12 Local first-visit skip L1 (deviceLocal) — work
      `cefa448` (2026-08-24). Become-current skip Layer 1 when
      `AssetAvailability.deviceLocal`. Widget W-15.12*. Kafka
      large-library later stalled on resolve-time full availability
      scan ("Loading library…") — **fixed by 15.15**, not rolled back
      here. i17 small/mostly-local hid the stall.
- [x] 15.13 Stale preview heal — work `a3d0375` (2026-08-24).
      Session `lookupIfCoverOnDisk` evicts token when cover file
      gone. Widget coverage; device verified in the 15.12–15.14c
      Kafka/i17 chain (no separate notes file).
- [x] 15.14 Peek cover reuse on deviceLocal become-current —
      work `d948f2e` (2026-08-24). Skip second `requestPreview` when
      peek file still on disk (W-15.14a). Device: same chain.
- [x] 15.14b Arm poster-hold at L2 apply when `canReuseCover` —
      work `18a2af8` (2026-08-24). W-15.14b. Kafka still showed
      intermittent revisit peek black-flash when peek file already
      evicted (`canReuseCover=false`) — covered by 15.14c.
- [x] 15.15 resolveSource empty availabilities + on-demand
      `getAssetAvailabilities` — work `b8071a1` (2026-08-24);
      ADR-033. Kafka Profile 2026-08-24: "Loading library…" reasonable
      duration **PASS**.
- [x] 15.14c DEVICE_LOCAL L2 apply always arms poster-hold —
      work `5667a09` (2026-08-24). W-15.14c (dead peek file).
      Kafka + i17 Profile 2026-08-24: video revisit peek black-flash
      **not re-observed (PASS)**. Still revisit ~0.5s corner spinner
      on Kafka = Known debt (Host temp vs L2-ready), not this phase.
- [x] 15.9 Cap close-out: Cap 15 `[x]`; YOU ARE HERE → Cap 17
      placeholder; PHASE_HISTORY this snapshot; ADR-033; Known debt
      (L2-ready vs Host temps; KVC row; debt **400** Picks it up
      still open at close-out)
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + ADR-033): (this commit)

Related ADR: ADR-031 (Accepted, `962b6d1`); ADR-032 (`9d546f2`);
ADR-033 (`b8071a1`).
Known debt at close: **400 still open** (Limited / local-only video
no Layer 1 poster — Host cannot invent pixels). 393 closed (15.11).
Session L2-ready vs display ≤1+1 / preview cap-3 temps (still
revisit spinner) recorded as a new row. iCloud load-speed / wait-UX
row unchanged. Do not treat 400 as closed because 393 or the spinner
debt were addressed.

## Main Browse Layer 1→2 chrome and iCloud availability hardening
— completed 2026-08-27

- [x] 17.1 Diagnosis (Tracks A/B/C) — notes
      `docs/acceptance/cap17-17.1-notes.md`; WT17 probes **never
      committed**
      — docs: `7a7c2f5`
- [x] 17.2 Contract freeze — ADR-034 Proposed
      — docs: `d65de06`
- [x] 17.3 Layer 1→2 handoff chrome unification (path-class wait
      chrome; a4 T=150 ms; promoted G/B/F1(+D))
      — work: `65ea272`; docs (ADR-034 Accepted): `03ca133`
- [x] 17.4 debt 400 wait-state presentation (coverless visibility;
      residual black accepted)
      — work: `c3aa2dc`; docs: `3ed9431`
- [x] 17.5 Layer-2 dwell N 500→300 ms
      — work: `15edc91`; docs (ADR-035 Accepted): `e56fa2a`; notes
      `docs/acceptance/cap17-17.5-notes.md`
- [x] 17.5b Retry visibility + corner L2 reassure
      — work: `527baeb`; docs (ADR-036 Accepted): `542ef1f`; notes
      `docs/acceptance/cap17-17.5b-notes.md`
- [x] 17.6 Device acceptance + Live L2→motion handoff latch
      — work: `a42abcd`; test: `4692ece`; docs (ADR-037 Accepted):
      `fb6af28`; notes `docs/acceptance/cap17-17.6-notes.md`
- [x] 17.7 Overlay capture-time honest presentation (~ exact +
      coarse relative bands; minute-level path reverted `2c0a090`)
      — work: `d9db8c7`; docs (ADR-038 Accepted): `16653be`
- [x] 17.9 Wait copy cleanup (delete center Layer2Waiting;
      source-switch L1 label delay; coverless re-enter `_loading` fix)
      — work: `f1ffadf`; docs (ADR-039 Accepted): `1aa3c66`
- [x] 17.8 Cap close-out: Cap 17 `[x]`; YOU ARE HERE → Cap 18
      placeholder; PHASE_HISTORY this snapshot; Known debt **400**
      Picks it up → Unassigned (accepted residual; no further fix
      scheduled); debt **403**-class stall/progress Unassigned;
      Layer2Waiting / tab Layer1 flash rows closed in **17.9**
      — docs (this commit)

WT17 throwaway probe logs were never committed.

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-034 (`65ea272`); ADR-035 (`15edc91`); ADR-036
(`527baeb`); ADR-037 (`a42abcd`); ADR-038 (`d9db8c7`); ADR-039
(`f1ffadf`).
Known debt at close: **400 still open** — Picks it up **Unassigned**
(accepted residual black per ADR-034; not Cap 17 unfinished work).
**403**-class iCloud load feel / stall·progress **Unassigned**
(17.5b Retry/reassure limb closed). Overlay capture-time closed
(17.7 / ADR-038). ≥T wait chrome / F1 wasted prepare / feed-shell
tab-switch polish Unassigned. Do not close 400 because 17.4
improved coverless visibility or 17.9 closed wait-copy rows.

## Main Browse playback controls and gesture arbitration (Cap 18) — 2026-08-31

- [x] 18.1 Contract freeze — ADR-040 Accepted
      — docs `9e4a04e` (Proposed) / `c745f4c` (Accepted); anchor `0df9ceb`
- [x] 18.2 Host runtime observe — work `7f74826`; docs `9a0b53a`;
      250 ms periodic + immediate emit; no dedupe; Mapper + Host XCTest +
      Dart platform (scrubber consumer → 18.5)
- [x] 18.3 Dual-signal + coordinator — work `84ef30c`; docs `f8988b9` /
      `9d1dea4` (ADR-026 narrow supplement); debt **395** implementation
- [x] 18.4 Tap + center affordance + lifecycle auto-resume — work
      `0df9ceb`; docs `c745f4c`; Kafka Profile PASS —
      `cap18-18.4-notes.md`; debt **434** closed; debt **441** opened
- [x] 18.5 Scrubber + progress-drag + preview bubble — work `3d115a4` +
      `04ef327` + `b2ceabd`; docs `7b9f43c` / `1ed7f0b`; device i17 Green +
      Kafka Profile PASS — `cap18-18.5-notes.md`; debts **442** / **443**
      Accepted (phase)
- [x] 18.6 Device acceptance — Kafka Profile + i17 Green PASS;
      deliberate **395-P** / **395-PP** + end-cap scrub; debt **442** Item
      clarified; debt **444** opened — `cap18-18.6-notes.md`; docs `688ec43`
- [x] 18.7 Cap close-out: Cap 18 `[x]`; YOU ARE HERE → Cap 19 placeholder;
      PHASE_HISTORY this snapshot; debt **395** Closed (intentional design)
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-040 (`0df9ceb`; 18.5 supplements `b2ceabd` / `1ed7f0b`);
ADR-026 (narrow supplement `f8988b9`).
Known debt at close: **395 closed** (intentional design); **434 closed**;
**440 closed**; **442** / **443** Accepted (phase); **441** Monitoring;
**444** Open → **Build a Pool, Ephemeral Pool, and Source ordering**;
**439** Open Unassigned (Live explicit replay). Do not close **442**, **443**,
**441**, or **444** in this close-out.

## Add to Album / Cap 19 entry chrome (Cap 19) — 2026-09-04

- [x] 19.1 Contract freeze — §5 complete (D1–D4); ADR-041 + Decision 20
      docs batch
- [x] 19.2a Limited album spike — work `3f7a8e4`; notes
      `docs/acceptance/cap19-19.2a-notes.md`
- [x] 19.2b Scrub drag playback fix — work `96d5ead`; ADR-040 Decision 13
      narrow supplement; device PASS i17 Green Profile
- [x] 19.2c Scrub preview/seek quantizer align — work `0ef9ef2`; ADR-040
      Decision 13 narrow supplement; device PASS i17 Green Profile
- [x] 19.2d Scrub seek-hold + live playhead ghost — work `7637812`;
      ADR-040 Decision 13 narrow supplement; device PASS i17 Green Profile
- [x] 19.2 Native album write path hardening — work `81e4b93`; ADR-013
      narrow supplement; notes `docs/acceptance/cap19-19.2-notes.md`
- [x] 19.3 WakeTok album bootstrap — work `1341e20`; notes
      `docs/acceptance/cap19-19.3-notes.md`
- [x] 19.4 Entry chrome + half-sheet — work `958178d`; notes
      `docs/acceptance/cap19-19.4-notes.md`
- [x] 19.5 Panel Add-to-Album picker — work `36c22ef`; notes
      `docs/acceptance/cap19-19.5-notes.md`
- [x] 19.5b Panel Add-to-Favorites — work `0fa4580`; notes
      `docs/acceptance/cap19-19.5b-notes.md`
- [x] 19.6 Left-swipe append — work `ce815f7`; notes
      `docs/acceptance/cap19-19.6-notes.md`; P-19.6-POP → 19.8
- [x] 19.7 Preference + polish — work `b73e4d0`; notes
      `docs/acceptance/cap19-19.7-notes.md`
- [x] 19.8 Device acceptance + close-out — work `a13adfa` (ADR-042
      Decisions 1–7 actionable + scrub gold ghost) + `17ec5a1` (Decision 8
      trailing chrome peek/cover hide) + `da34f93` (left-swipe drag copy /
      icons); docs ADR `0eaa4be` / `4a406a1`; owner Kafka + dual-entry /
      Limited matrix PASS; Cap 19 `[x]`; YOU ARE HERE → Cap 20 placeholder;
      PHASE_HISTORY this snapshot; debt **447** unchanged Accepted (phase);
      debt **448** opened (interactive-pop residual, P-19.6-POP note)
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-041 (`372175c`); ADR-042 (`a13adfa` / Decision 8
`17ec5a1`); ADR-040 D13 / D15 / D18 / Decision 20 supplements; ADR-013
narrow (`81e4b93`).
Known debt at close: **445** Accepted (permanent); **446** / **447** /
**448** Accepted (phase); **421** Open (Settings Limited — out of Cap 19);
**444** Open → Build a Pool Cap. Do not close **447** or **448** in this
close-out.

## Display magnification (pinch to zoom, lightweight) (Cap 20) — 2026-09-05

### Landmark constraints (long-lived Cap 20 boundaries)

1. **Decision 13 / no-precedent Host API.** Cap 20 shipped with **zero
   SQLite** and **no new general Pigeon / Host zoom surface**. The **only**
   Cap 20 exception to Decision 11’s “no new Pigeon / no Host zoom API”
   rule is Decision 13: one narrow method
   `PlaybackApi.setDisplayMagnification(scale, translationX, translationY)`
   that drives the Platform View **inner** magnification content while the
   Flutter embedding–owned **outer** root stays identity (Decision 13
   supplement `282009e` / `ca3b4ed`). This revise is **not a precedent**
   for later Caps to add Host zoom APIs without a fresh owner pass and
   ADR (stop-and-re-discuss gate stands).

2. **D5 max scale = 4× — empirical lock, not a derived optimum.** Cap 20.6
   locked `kCap20MaxScale = 4.0` after Kafka + i17 soak PASS, with a
   one-time reasonableness check against **Photo-App-A** (peer ~fixed 4×
   ceiling) — **not** an ongoing competitor-parity promise, and **not** a
   math optimum from pixel density or a measured performance cliff.
   4× remains the sole Photos known delta (fixed multiplier vs Photos’
   resolution-based cap). Raising the ceiling later is **out of Cap 20**
   and needs a **new owner pass**, including re-validation of scopes
   **this 4× lock did not cover**:
   (a) **Low-resolution still clarity** under a higher fixed multiplier —
       WakeTok does not float the cap by resolution the way Photos does;
       soft/pixelated stills may look obviously soft well before a new
       numeric ceiling;
   (b) **Kafka (performance-floor) hand-feel / hitch** at the new ceiling —
       4× PASS does not imply higher multipliers’ render/sample cost;
   (c) **Video L2 Decision 13 native path stability** at higher scale —
       armed `setDisplayMagnification` on **inner** magnification content
       (outer identity); watch for Platform View composition / frame-set
       edge cases of the class that previously surfaced as the “shrink /
       outer-transform” failure mode (`282009e`);
   (d) **Reset / pan feel** — larger max scale amplifies on-screen
       displacement for the same finger travel; chrome and clamp feel may
       need retuning.

### Phase snapshot

- [x] 20.1 Contract freeze
      — D1–D6 locked (D7/D8 Out / no-touch); Live PV scale spike
        **cancelled**; ADR-043 Accepted; GLOSSARY §18 adds Display
        Magnification / pinch / Reset (Fit vs fit disambiguation)
- [x] 20.2 Magnification signal + arbitration wiring
      — work `ae9cb7e`; stub → `browseStillMagnifiedProvider`;
        PageView lock + left-swipe guard; T-20.2-12a/12b
- [x] 20.3 Still path (persistent pinch + pan + clamp-to-fit + Reset;
      Live static / animated as still)
      — work `e6515ea`; PageView-outer host; Plan A; T-20.3-1…11
- [x] 20.4 Video path (transient; release → fit; D3) + L1 unify
      — work `ca3b4ed` (Decision 13) + `32d149f` (L1 unify / native push
        gate / T-20.4-12); Kafka Profile L2 smoke PASS
- [x] 20.5 Live motion-window gate
      — work `114f393`; Host mode-none + rising-edge coverage;
        i17 Live smoke PASS
- [x] 20.5b Double-tap to exit persistent magnification
      — work `66fc463`; still / Live-static L2 only; enter stays Out;
        notes `cap20-20.5b-notes.md`
- [x] 20.6 Device acceptance
      — work `bc15517` (D5=4× / letterbox `W-14.6c` / Q2 lock); docs
        `e49377d`; notes `cap20-20.6-notes.md`; Kafka primary + i17
        short retest; Q2-A keep; B.1 PASS; debts **451** Closed /
        **452** Open; **453** Closed earlier (not ADR-043)
- [x] 20.7 Cap close-out: Cap 20 `[x]`; YOU ARE HERE → Build a Pool…;
      PHASE_HISTORY this snapshot
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-043 (`ae9cb7e`; Decision 13 `ca3b4ed` / inner
`282009e`; Decision 14 `32d149f`; D7 exit `66fc463`; D5=4× `bc15517` /
docs `e49377d`); ADR-040 Decision 16 / Decision 20.

Known debt at close (unchanged Status in 20.7): **449** Open (no push
CI); **452** Open (degenerate pixel dims); **448** Accepted (phase) Out
of Cap 20; **450** / **451** / **453** Closed. Do not flip these in
this close-out.

### Related work during Cap 20 (footer — not phases)

- **GLOSSARY history purge (privacy; Cap 20.2 window, 2026-09-04) —
  not a 20.1 deliverable.** Distinct from the 20.1 §18 term add.
  Trigger: remove a previously published glossary from history. Method:
  `git filter-repo` rewrite of **`main` and `spike/poc`**. Impact:
  nearly all historical commit SHAs changed; docs anchors
  batch-remapped (`93e34eb` on main, `292511c` on poc notes);
  pre-purge SHAs obsolete. After the purge the glossary stays
  **local-only / gitignored**. Heaviest repo operation in Cap 20 — do
  not collapse into the 20.1 phase line.
- `3d29823` — still L1↔L2 black-flash / debt **450** Closed
- `282009e` — video shrink C + release spike A (Decision 13 inner)
- `81904e1` — media chrome layout (shared browse; **not** ADR-043)
- `7f43863` — Live AppLifecycle unload / debt **453** Closed (Cap 9 /
  ADR-019; Cap 20.5 Host gate made gap visible)

---

## Path correction — media-chrome-layout-notes (2026-09-07)

Forward-pointer only. Does **not** edit the Cap 20 entry above.

- **Path correction (Cap 21.4b docs; work `67cb08b`):**
  `docs/acceptance/media-chrome-layout-notes.md`, referenced in the
  Cap 20 entry above, has moved to
  `docs/reference/media-chrome-layout-notes.md`. Original Cap 20 entry
  text is unchanged. Live Contract pointers: `docs/STATE.md`.

---

## Build a Pool, Ephemeral Pool, and Source ordering (Cap 21) — 2026-09-08

- [x] 21.1 Contract freeze — ADR-044 Proposed
      — docs `2b7ab4d`; D1–D7 + D6.1–D6.4 locked
- [x] 21.2 BrowseChromeState + 6 call-site migration + fingerprint cache
      — work `a695d2f`; ADR-044 Accepted (docs `8514c16`); debt **454**
        Closed (test assert; not 21.2 product)
- [x] 21.3 Four-control top chrome (shell + layout + chip + peek)
      — work `67f31b0`; W-2′ + U-21.3-*
- [x] 21.4 Build a Pool Screen (multi-select / reorder / ≤30 / Start)
      — work `74c84e1`; U-21.4-1…11; ephemeral `feedSourceKind` →
        `entireLibrary`
- [x] 21.4b Smart albums in Build catalog (ADR-044 §11)
      — work `67cb08b`; boundary
        `docs/reference/cap21-smart-album-boundary.md`; built-ins omitted
        from Build (Accepted deviation)
- [x] 21.5 Pool-path polish (honesty / a11y / dead routes)
      — work `80128a3`; ADR-045 Accepted (`c923bce`); debt **455**
        opened → Cap 22; ZH Full Access align `8c2be08`
- [x] 21.6 debt 444 — honest feed failure
      — work `a448989`; debt **444** Closed; residuals **456** /
        **457** Open; notes via STATE + Cap 21.6 device smoke
- [x] 21.7 Device acceptance
      — work `701bb00` (U-21.7-C); docs `b6a0bdc`; notes
        `docs/acceptance/cap21-21.7-notes.md`; Kafka primary
        A/B/C/F/G/H/I + i17 short C/G/I PASS; D/E SKIP (U-21.4)
- [x] 21.8 Cap close-out: Cap 21 `[x]`; YOU ARE HERE → Saved Pool
      persistence…; PHASE_HISTORY this snapshot; ADR-044 / ADR-045
      already Accepted; debt **444** Closed by Cap 21.6 (`a448989`)
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-044 (`a695d2f`; Proposed `2b7ab4d`); ADR-045
(`80128a3`).
Known debt at close: **444** Closed by Cap 21.6; **454** Closed;
**455** Open → Cap 22; **456** / **457** Open (21.6 residuals);
still-in-library Cap after Cap 22 (456 Part B); Cap 20 residuals
**449** / **452** Open. Do not flip **455** / **456** / **457** in
this close-out.

---

## Saved Pool persistence, reopen, management, and capacity limits (Cap 22) — 2026-09-10

- [x] 22.1 Contract freeze — ADR-046 Proposed
      — docs `1b34901`; D1–D9 locked
- [x] 22.2 Drift/SQLite baseline + SavedPoolRepository
      — work `d62e962`; ADR-046 Accepted (docs `69c6fd5`)
- [x] 22.3 Save UX
      — work `4db65ec`; docs `028bbc4`; ADR: D3–D5 (later narrowly
        superseded in part by ADR-047)
- [x] 22.4 Saved chrome
      — work `0ca1198` + supplemental `0b68e01`; ADR-047 Accepted
        (docs `d775523`); debt **455** refresh on list/Info; debt
        **458** Monitoring (Live page-snap; not Saved causal)
- [x] 22.5 Misc polish
      — work `7350f67` + `fd662c1`; ADR-048 work `fbf2e82` Accepted
        docs `0e87b5b`; debts **459**–**462** Closed; **463**
        Accepted (permanent); **464** Open; notes
        `cap22-22.5-endless-round-bridge-notes.md`; docs `bdf2fc4`
- [x] 22.6 Device acceptance
      — work `862ceba` (U-22.6-H); docs `f846396`; notes
        `cap22-22.6-notes.md`; full A–I PASS Kafka + i17 (2026-09-10);
        debt **455** verified (Status flip in 22.7)
- [x] 22.7 Cap close-out: Cap 22 `[x]`; YOU ARE HERE → still-in-library
      gate…; PHASE_HISTORY this snapshot; debt **455** Closed; ADR-046
      / ADR-047 / ADR-048 already Accepted
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-046 (`d62e962`); ADR-047 (`0b68e01`); ADR-048
(`fbf2e82`).
Known debt at close: **455** Closed by Cap 22; **456** / **457** Open
(still-in-library Cap = **456** Part B); Cap 20 **449** / **452** Open;
**458** Monitoring; **463** Accepted (permanent); **464** Open
(delete-original intent park). Do not flip **456** / **457** / **464**
in this close-out.

---

## Current-asset still-in-library gate for mutation chrome (Cap 23) — 2026-09-10

- [x] 23.1 Contract freeze — ADR-049 Proposed
      — docs `25689b0` / Contract pointer `3c40499`; bare **456** →
        **456a** / **456b**
- [x] 23.2 Still-in-library provider + probe seam
      — work `4004ad1`; docs `95f5119`
- [x] 23.3 Shared dialog + mutation entry wiring
      — work `32a3617`; docs `de0ed78`
- [x] 23.4 Device acceptance
      — work `893c8fb`; docs `0ba5f22`; notes
        `docs/acceptance/cap23-23.4-notes.md`; full A–G PASS Kafka +
        i17; debt **456b** Closed
- [x] 23.5 Cap close-out: Cap 23 `[x]`; YOU ARE HERE → Soft-delete
      current asset to Photos Recently Deleted…; PHASE_HISTORY this
      snapshot; ADR-049 Accepted; **456b** already Closed at 23.4
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + ADR-049 Accepted): (this commit)

Related ADR: ADR-049 (`32a3617`; related `4004ad1`, `893c8fb`;
Proposed `25689b0`).
Known debt at close: **456b** Closed by Cap 23.4; **456a** / **457**
Open; Cap 20 **449** / **452** Open; **458** Monitoring; **463**
Accepted (permanent); **464** Open (soft-delete Cap next — intent
park until ADR-050). Do not flip **456a** / **457** / **464** in this
close-out.

## Soft-delete current asset to Photos Recently Deleted (Cap 24) — 2026-09-12

- [x] 24.1 Contract freeze — ADR-050 Proposed
      — docs `39b20c1` / Decision 7 refine `809ba6f`
- [x] 24.2 Host soft-delete write + Pigeon
      — work `32d4bd1`; docs `166faf7`; Fake availability align
        `1fcdbd1` (schedules **465** / **466** / **467** → 24.5.5)
- [x] 24.3 Action Column "…" + half-sheet chrome + confirm dialog
      — work `f4928b6`; docs `b7c3b8f`; layout-notes §7 indices
- [x] 24.4 Session Queue remove + advance on success
      — work `52b6c39`; docs `e16ffd8`
- [x] 24.4b Soft-delete session working set survives Queue rebuilds
      — work `0ccc8fa`; docs `f2ae076`
- [x] 24.4c Process soft-delete exclusion across cached Session starts
      — work `0b6c7c6`; docs `6f1a953`
- [x] 24.4d Soft-delete: system consent only (drop App confirm)
      — work `6c5f39a`; docs `baa7be6`; Decision 3 revised
- [x] 24.5 Device acceptance
      — docs `84960b0`; notes `docs/acceptance/cap24-24.5-notes.md`;
        Kafka + i17 PASS; chrome polish `8577cf8` / `aa35391` /
        `c9d186e`; Meta-crush gap note `c1c4a87`
- [x] 24.5.1 Half-sheet panel crush over Platform View (tint 0.96)
      — work `ae8d8cd`; docs `9c12947`
- [x] 24.5.5 Feed / wait-chrome widget-test harness align
      — work `d62ad70`; docs `f5f45a6`; debts **465** / **466** /
        **467** Closed; full `flutter test` green
- [x] 24.6 Cap close-out: Cap 24 `[x]`; YOU ARE HERE → Share current
      asset from Action Column…; PHASE_HISTORY this snapshot;
      ADR-050 Accepted (`32d4bd1`); debt **464** Closed + **469**
      Accepted (permanent); layout-notes Zone overview / §2 wording
      aligned with Cap 24.3 indices
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + ADR-050 Accepted + layout
notes L51/L70): (this commit)

Related ADR: ADR-050 (`32d4bd1`; related `f4928b6`, `52b6c39`,
`0ccc8fa`, `0b6c7c6`, `6c5f39a`, `ae8d8cd`, `d62ad70`; Proposed
`39b20c1`).
Known debt at close: **464** Closed (soft-delete intent); **469**
Accepted (permanent) Empty/purge; **465** / **466** / **467** Closed
by Cap 24.5.5; **456a** / **457** Open; **458** / **468** Monitoring;
**463** Accepted (permanent). Do not flip **456a** / **457** / **469**
in this close-out.

## Share current asset from Action Column (Cap 25) — 2026-09-15

- [x] 25.1 Contract freeze — ADR-051 Proposed (docs); lock Q1–Q6;
      narrowly supersede ADR-050 D2 Action Column index layout
      (…=0, Share=1, Album=2); update
      `docs/reference/media-chrome-layout-notes.md` §7 indices;
      Host presentShareSheet + error/latch/iPad notes in ADR body
      — docs `b2f78b3`
- [x] 25.2 Host present System Share Sheet + Pigeon + Fake
      — work `99c2e73`; docs `dd4f8ca`
- [x] 25.3 Action Column Share icon (index 1) + Album slot → index 2
      — work `c3b5a58`; docs `78a09b2`
- [x] Live-as-still + non-degraded present (D12 / D13)
      — work `a671881`
- [x] Bug#1 Hybrid Composition share-sheet hit-test gate
      — work `aa22a04`
- [x] Decision 15 exclude saveToCameraRoll
      — work `39f04a4`; docs `5200f38`
- [x] Decision 14 Share enable L2 + Live gate (+ Live watchdog)
      — work `c1d7d2f`
- [x] 25.4 Device acceptance (Kafka + i17)
      — docs `9a0cc2a`; notes `docs/acceptance/cap25-25.4-notes.md`
- [x] 25.5 Cap close-out: Cap 25 `[x]`; YOU ARE HERE → Auto-play
      Presets and Mode Eligibility Rule…; PHASE_HISTORY this snapshot;
      ADR-051 Accepted (`99c2e73`); Known debt close count = 0
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + ADR-051 Accepted): (this commit)

Related ADR: ADR-051 (`99c2e73`; related `c3b5a58`, `a671881`,
`aa22a04`, `c1d7d2f`, `39f04a4`; Proposed `b2f78b3`; 25.4 docs
`9a0cc2a`).
Known debt at close: Cap 25 close count = **0**. Out of Cap 25:
Bug#2 / `WT_CAP25_PROBE` cleanup (scheduled after Bug#2); **456a** /
**457** Open; **458** Monitoring; **469** Accepted (permanent).


## Live Photo long-press replay + "…" size + Add-to-Album (Cap 26) — 2026-09-18

- [x] 26.1 Contract freeze — ADR-052 Proposed
      — docs `fd7d720`
- [x] 26.2 Live long-press → play-only / silent re-request replay
      — work `cab0747`; docs `ae5b7bc` (D11; debt **470** Accepted
        (phase))
- [x] 26.3 Overlay row-3 Animated still label
      — work `fc0bfcc`; docs `8e3d163` (ADR-053 Accepted)
- [x] 26.4 "…" half-sheet size row
      — work `c1a0d13`; docs `f119b41`
- [x] 26.4a Meta Overlay: keep chrome across still L1→L2 cover path
      upgrade
      — work `aee8ba5`; docs `a76be46` (debt **472** Closed)
- [x] 26.5 "…" Add-to-Album second entry
      — work `7001e6e`; docs `768c295`
- [x] 26.4b Misc polish (media / "…" chrome) + Live ended-watchdog
      arm tighten
      — chrome `8a0494e`; watchdog `2d12e39`; docs `eec4ca9`
        (ADR-052 D4 narrow tighten)
- [x] 26.4c Action Column mute while Layer 1 not painted
      — work `32dd521`; docs `f7fd505` (ADR-054 Accepted; debt
        **473** Closed)
- [x] 26.5a Live long-press release-to-stop (Photos press-hold parity)
      — work `a106484`; ADR amend `22b13bc`; docs `5cbbb68`
        (debts **474** Accepted (phase), **475** Monitoring)
- [x] 26.6 Device acceptance (Kafka + i17) + Cap close
      — notes `docs/acceptance/cap26-26.6-notes.md`; neighbour-wipe
        fix `f4d0009` / debt **476** Open (`5532bf8`); C/D/I/J both
        devices PASS 2026-09-18; ADR-052 Accepted (`cab0747`);
        debt **439** Closed; YOU ARE HERE → Auto bottom-nav slot
        redefinition…
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + ADR-052 Accepted + 26.6
notes): (this commit)

Related ADR: ADR-052 (`cab0747`; related `fc0bfcc`, `c1a0d13`,
`aee8ba5`, `7001e6e`, `8a0494e`, `2d12e39`, `32dd521`, `a106484`,
`f4d0009`; Proposed `fd7d720`; 26.5a amend `22b13bc`). ADR-053
(`fc0bfcc`); ADR-054 (`32dd521`).
Known debt at close: **439** Closed by Cap 26. Out of Cap 26:
**470** Accepted (phase); **474** Accepted (phase); **475**
Monitoring; **476** Open. Do not flip **475** / **476** in this
close-out.


## Auto bottom-nav slot redefinition — order-control sheet (Cap 27) — 2026-09-21

- [x] 27.1 Contract freeze — STATE Cap line + Phase Roadmap;
      ADR-055/056/057 Proposed; amend texts locked; debt 421 overlay
      audit note; v2 leave-Browse-keep dependency row; no `lib/`
- [x] 27.2 Temp peek promote (ADR-057) — explicit
      promoteCurrentSessionToSavedPool; shared composition-root
      Origin-delta signal; sticky `feedDataSourceId`; Session Origin
      `listen`; unit+widget; Kafka+i17 smoke PASS
      — work `0b9246b` / `9a61b0e`
- [x] 27.3 OrderPolicy rename + preference + builders (ADR-056) —
      newestFirst/oldestFirst/shuffle; All prefetch; rank map;
      CFG/SQ/SHUF rename; All-rank probe PASS
      — work `ec7fbb1`
- [x] 27.4 Bottom bar + order sheet UI (ADR-055) — delete Clips/Auto;
      confirm/cancel sheet; device-local remount L1-stall (debt **477**)
      — work `893c296`
- [x] 27.5 Confirm apply + ADR-027 Settings-only — short verification
      against `893c296` (no new product scope)
- [x] 27.6 Device acceptance (Kafka + i17) + Cap close
      — notes `docs/acceptance/cap27-27.6-notes.md`; gate HEAD
        `ce05965` (zh sheet `f08166a`; zero-safe-area pad);
        mid-Cap inserts: debt **479** `8d6d7cc` (i17 soak only);
        cold prefer-Host `3bc2bad`; visual lock `1cbf3a5` /
        `dc77086`; Built-in width `164528a`; Listen ADR amend
        `e1b2f94`; debt **478** remains Open
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + 27.6 notes): (this commit)

Related ADR: ADR-055 (`893c296`); ADR-056 (`ec7fbb1`); ADR-057
(`9a61b0e`); narrow amends ADR-022 D4/D5, ADR-027 Decision 3,
ADR-044 D6.1, ADR-046 D4.
Known debt at close: Cap 27 close does **not** close **478** (Open —
non-deviceLocal remount). **477** / **479** Closed earlier in Cap 27.


## Leave Browse keep queue progress + Browse meta hide toggle (Cap 28) — 2026-09-22

- [x] 28.1 Black-frame root-cause under **then-current reset** logic
      (Kafka Profile `wtlive.log`): soft L1 + Cap 27.4 prefer-Host
      hardReload empty window; no-scroll = Loading item. Product code
      unchanged in this phase; probes later landed with keep work.
- [x] 28.2 Keep feasibility (local spike `spike/cap28-28.2-keep-temp`
      **not merged**): omit Settings `restartSession` / `setIndex(0)`
      only. Kafka + i17: Settings black / Loading item gone; raw
      playback gap confirmed → fix in 28.4 via `settingsResume`.
      Spike deleted after 28.4 (`e34fe9e`).
- [x] 28.3 Docs: Capability Roadmap / Phase / YOU ARE HERE; ADR-058
      Proposed; Known debt **480** (Confirm/Endless remount dual
      symptom). Docs-only.
      — docs `dcce35f`
- [x] 28.4 Formal keep + explicit `settingsResume` (video playhead +
      pause intent; Live → static still) + Settings leave chrome; A′
      soft resume for completed video; phase + chrome probes. Debt
      **481** logged (one poster/cover frame). ADR-058 Accepted.
      — work `2c6e3b3`; docs `36ce2e4`; spike delete `e34fe9e`
- [x] 28.5 Access-scope single authority
      (`notifyAccessScopePossiblyChanged`): Limited picker every
      dismiss dirty; Browse immediate / Settings deferred; rewrite
      `requestAccess` grant-complete off bare `restartSession`.
      — work `c5d2c09`; docs `6c0374a`
- [x] 28.6 Meta three-row hide toggle (Settings **Browse display**;
      process-only; paint-only; Show item details ON=show polarity B).
      — work `1aa171c`; docs `dbdfc9f`
- [x] 28.7 Architecture + localization full-suite + remount-retarget
      (`W-28.7-479-sticky` via access-scope Settings path; keep
      prefer-Host).
      — work `5f4977c`; docs `de3c4e8`
- [x] 28.8 Device acceptance Kafka + i17 (A/B/C PASS; D access-scope
      N/A — no Limited manage UI yet; automation covers contract)
      — notes `docs/acceptance/cap28-28.8-notes.md`; gate HEAD
        `de3c4e8`
- [x] 28.9 Cap close-out: Cap `[x]`; PHASE_HISTORY this snapshot;
      YOU ARE HERE → Debt 421 (phases placeholder; Cap 28.5 authority
      already on `main` — 421 is UI entry only)
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + 28.8 notes): (this commit)

Related ADR: ADR-058 (`2c6e3b3`; Proposed `dcce35f`; Accepted docs
`36ce2e4`).
Known debt at close: **480** Open (Confirm/Endless remount black /
Loading-item flash — Settings limb closed by keep). **481** Open
(one poster/cover frame on Settings resume — intentional Q-PV=B
trade-off). **479** Closed earlier (Settings remount limb dissolved
by keep; sticky remaining path covered by Cap 28.7). Do not flip
**480** / **481** in this close-out. Debt **421** is next Cap (UI
only).

## Debt 421 — Limited Access manage entry restored (Cap 29) — 2026-09-23

- [x] 29.1 Overlay stack audit vs Cap 7 / Cap 27
      (acceptance `docs/acceptance/cap29-29.1-overlay-audit.md`;
      A4/C1/C2 = CODE (+ optional SIM); B1 = CODE (`kDebugMode`);
      DEVICE Manage/notch → 29.4; ADR-059 Proposed; owner PASS
      2026-09-22)
      — docs `9a0612a` (phases + ADR-059 Proposed with Cap lock)
- [x] 29.2 Settings Photos Access section
      (UI + Manage → `presentLimitedLibraryPicker` only; Open
      Settings → `openAppSettingsProvider` only — Limited and Full
      alike, never notify; exit: SafeArea + Gate switch untouched)
      — work `8ac86db`; notes `docs/acceptance/cap29-29.2-notes.md`
- [x] 29.3 Tests
      (architecture allowlist: zero `.restartSession(` under
      `lib/features/**`; exact allowlist
      `access_scope_authority` + `browse_session_providers`; Settings
      section token bans; negatives under systemTemp)
      — work `e213856`; notes `docs/acceptance/cap29-29.3-notes.md`;
        docs `7a5fbc9`
- [x] 29.4 Device acceptance
      (Kafka + i17 PASS; Documents `cap29_access_scope.log` probe;
      Manage / Open Settings / Full matrix; every-dismiss rebuild
      cost recorded; debts **480** / **481** known — do not fix)
      — probe work `82eaef3`; notes
        `docs/acceptance/cap29-29.4-notes.md`
- [x] ADR-059 D10 — access-scope consume side effects
      (before `restartSession`: clear `browseSnapshotCacheProvider` +
      `mainBrowseFeedIndexProvider` → 0; not folded into shared
      `restartSession`; Origin / Confirm unchanged; does not amend
      ADR-058 D4 trigger rules; W-29.4-1 / W-29.4-2)
      — work `804eb42`; Accepted docs `89017ac` (anchors `8ac86db` +
        `804eb42`)
- [x] 29.5 Cap close-out: Cap `[x]`; PHASE_HISTORY this snapshot;
      debt **421** Closed; YOU ARE HERE → First-launch vertical-swipe
      guidance (phases placeholder)
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-059 (UI `8ac86db`; D10 `804eb42`; Accepted docs
`89017ac` — narrowly does not amend ADR-058 Decision 4; D10 consume
side effects only). Complements ADR-058 D4 authority path.
Known debt at close: **480** / **481** remain Open (out of Cap 29).
Debt **421** Closed by Cap 29.
Related polish (not a Cap 29 phase): Limited Create helper EN/zh_Hans
gap + stadium center — `9d42fab` (layout notes §11.3; ADR-059 D1 left
Browse Create helper as existing chrome — maintenance bugfix, not
421 decision narrative).

## First-launch Browse guidance (Cap 30) — completed 2026-09-25

- [x] 30.1 Contract freeze — ADR-060 Proposed; notes
      `docs/acceptance/cap30-30.1-notes.md` (docs-only; freeze
      `d65af35`)
- [x] 30.2 Step KV + ordered orchestrator + D6 arm gate (logic/tests)
      — work `da33d41`; notes `docs/acceptance/cap30-30.2-notes.md`
- [x] 30.3 `<1>` centered vertical up/down coach UI — work `524b28b`;
      notes `docs/acceptance/cap30-30.3-notes.md`
- [x] 30.4 `<2>` Create Pool anchored tooltip — work `53860fd`;
      notes `docs/acceptance/cap30-30.4-notes.md`
- [x] 30.5 Verify D6 vs Cap 19 tip + coach polish — work `21ba370`;
      notes `docs/acceptance/cap30-30.5-notes.md`; reference
      `docs/reference/first-launch-browse-guidance.md`
- [x] 30.6 D7 left-swipe copy relocate + final ARB + P4 — work
      `0897ce5`; tip caret follow-up `057deb9`; notes
      `docs/acceptance/cap30-30.6-notes.md`
- [x] 30.7 Device acceptance + Cap close-out docs
      (Kafka + i17 M1/M2/M4 PASS; full `flutter test` PASS; ADR-060
      Accepted multi-anchor A; gesture baseline + Layer1 edges in
      reference / notes `379b589`; test hardening `bacfb7d`)
      — docs (this commit)

Docs close-out (STATE + PHASE_HISTORY + ADR-060 Accepted): (this commit)

Related ADR: ADR-060 Accepted (2026-09-24) on
`da33d41`+`524b28b`+`53860fd`+`21ba370`+`0897ce5`; Consequences record
P3 per-step durations, D7 final copy, outward caret, gesture baseline.
Complements ADR-041 (D6 narrow gate only). Known debt at close:
**480** / **481** remain Open (out of Cap 30).


## Pre-v1 bug fix and UI polish sweep (Cap 31) — completed 2026-10-03

Contract: Settings hierarchy/weight + Live Photo album-case fix +
video black-frame dig + free fix/polish bucket + probe/debug cleanup
(31.5) + competitor-codename full-repo scan (after 31.1–31.5) +
device acceptance / Cap close-out; acceptance kin bugs OK; **no new
features**; Cap 30 close boundary (debug / fix / non-behaviour polish
only). No separate contract-freeze phase — Capability Roadmap line is
the boundary. Insert 31.Na / 31.Nb under a main phase when that item
needs deeper split; do not renumber later mains. Sequential only (not
parallel tracks).
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 31.1 Settings hierarchy / weight / info organization
      (title / subtitle / body layering; long copy into info bubbles;
      no full EN/ZH copy sweep; no privacy / about screens — those
      stay on post-v1 Settings Cap)
      — work `bac2521` + `809d238` + `4b335bf` + `edf46ab`
        (+ test `02b26f6`); ADR-061 Accepted; owner accepted
        2026-09-28
- [x] 31.2 Live Photo: album-case triage → diagnose / fix
      (map each album case to debt **470** / **471** and ADR-051
      Decision 12 — reuse vs new path; owner-confirmed bugs, do not
      re-litigate “is it a bug”; deepen with 31.2a / 31.2b if needed)
  - [x] 31.2a Single-asset case (IMG_1935: `PHLivePhotoView` never
        delivers `didEndPlaybackWith`) — work `b8b7b9b`; ADR-063
        Accepted; owner accepted 2026-09-28 (dual-device + probe-free
        recheck); notes `docs/acceptance/cap31-31.2-notes.md`
  - [x] 31.2b Fixed-condition case (Live Photos shot of a computer
        screen); split: 31.2b-2 share first, then 31.2b-1 still moiré;
        notes `docs/acceptance/cap31-31.2-notes.md`
    - [x] 31.2b-2 Third-party share extensions dismiss ~1 s after
          opening → still share hands over the original file with
          location removed — work `bd6a870`; ADR-064 Accepted; owner
          accepted 2026-09-29 (i17 Release); debt **484** Open
    - [x] 31.2b-1 Still moiré vs Photos (Impeller one-step bilinear
          downscale) → Host renders Layer 2 and the Live key still at
          screen size (ImageIO; original fetch kept for Tier 4 size and
          capture time) — work `7d3d450`; ADR-065 Accepted; owner
          accepted 2026-09-29 (Kafka full + i17 visual); memory via
          `phys_footprint` file log (ADR-031 D10(3) plateau); "visual
          sharpness vs Photos" + "iCloud file size" added to still
          acceptance items (notes)
- [x] 31.2c `roundEpoch` remount head chrome flicker (acceptance
      kin bug found during 31.2b-1; pre-existing; still and Live
      pools): (A) Feed `roundEpoch` listener clears the three shell
      gates before the new tree's first frame → debt **485** Closed;
      (B) remount Host still APPLY holds a Loading shell over the
      mounted cover until decode-ready (Live prepare deferred) and
      (C) born-current page tags Cap 17.3 a4 before its first frame
      → debt **480** Closed; coverless remount-head video unchanged
      (ADR-054 icon timing verified); debt **476** untouched — work
      `08aa987`; ADR-066 Accepted; owner accepted 2026-09-29 (i17 +
      Kafka Release); notes `docs/acceptance/cap31-31.2-notes.md`
- [x] 31.3 Video one-frame black dig (frictional; cause is an
      inference): video slot backgrounds cleared so the poster shows
      until the first frame; L1 previews report asset dimensions +
      native letterbox bars cover the poster/video seam; late poster
      for coverless remount video heads; coverless L2-ready entry is a
      revisit miss; Meta shown only after the feed settles → debt
      **441** Closed — work
      `a743521` + `960ac21` + `384fc67` + `61dcf27` + `8b6334f` +
      `f451166`; ADR-068 Accepted; owner accepted 2026-10-01 (i17 +
      Kafka); notes `docs/acceptance/cap31-31.3-notes.md`
- [x] 31.4 Free fix / polish bucket
      (owner may add items anytime; each new item: one acceptance-notes
      line “owner proposed XX; fix/polish because YY” before code;
      no mandatory new debt/ADR; **no new features**; filed items so far
      live in `docs/acceptance/cap31-31.4-notes.md` — check that file
      before assuming this bucket is empty; Known debt review (every
      Open / Monitoring row) runs last in 31.4, after all other items,
      with the owner going through one row at a time)
      — work `02b26f6` + `e9765db` + `7d47ef3` + `4261a06` + `f176ebf`
      + `9785892` + `735befb` + `aef5862` + `ed344ed` + `9d54313`;
      ADR-062 / ADR-067 / ADR-069 / ADR-070 Accepted; debts **397** /
      **406** / **418** / **420** Closed; Known debt review done (owner,
      2026-10-02); notes `docs/acceptance/cap31-31.4-notes.md`
- [x] 31.4a Live long-press replay failure feedback
      (owner observation 2026-10-02, iPhone 13 Pro offline: a Live
      Photo whose motion is only in iCloud fails the long-press replay
      with no visible feedback; scope: center "!" plus one neutral line
      (new key, announced once to VoiceOver) while the finger stays
      down, on a replay failure that arrives while the finger is
      still down — finger already up or a cancel does not show it;
      auto-play failure stays silent)
      — work `ee47970` + `7450e94` + `e0c434c`; ADR-071 Accepted;
      debt **436** Closed; debt **488** Accepted (phase); notes
      `docs/acceptance/cap31-31.4a-notes.md`
- [x] 31.5 Probe / debug cleanup (pre-v1)
      (**Inventory layers A–D**, owner 2026-09-27 chat — not
      “Settings-only vs whole-repo”.)
      **In scope this phase:**
      (1) **A1+A2** — remove Settings-visible Cap 27 L1-stall + Cap 28
      live probe sections (`!kReleaseMode` mounts in Settings
      `ListView`); product Settings chrome only.
      (2) **D1** — gate `ScrubPreviewProbe` (and its Host call sites)
      + Release-only filter for the `WT18.5` Dart debugPrint lines in
      main() so **Flutter/App Store Release is silent**; keep Debug+Profile
      emission if still needed for soaks. **Do not** implement the
      Release gate as bare `#if DEBUG` alone (Profile iOS usually has
      `DEBUG` false — that would also kill Profile Console). Prefer a
      Release-vs-(Debug|Profile) split (e.g. Dart `!kReleaseMode`
      wired once, or an equivalent compile flag).
      (3) **B1** — delete the `Cap27L1StallProbe` implementation
      (`cap27_l1_stall_probe*.dart` + Browse call sites) together with
      A1 (debt **478** Accepted (phase), owner Cap 31.4 debt review).
      **Explicit start gate:** before any 31.5 code, confirm 31.2 /
      31.3 no longer need A1/A2 buttons or B1/B2 Documents logging;
      do not assume “later phase number ⇒ safe.”
      **B1 deleted, B2–B4 kept (owner 2026-10-02):** debt **478** already
      decided B1's deletion. B2 (`wtlive.log`), the Cap 28 chrome-axis
      probe + Browse Host (B3), and the Cap 29 access-scope probe (B4)
      are passive recorders that work without a Settings entry and are
      Release no-ops (checked on a Release build). Deleting B2/B3 would
      touch about 14 more Browse feed call sites; B4 sits in the
      V1-verified Limited access authority path — not worth touching
      for a no-op. B2 loses `teeCap27` with B1.
      **Out of scope / deferred:**
      — **A3+C** library_smoke Debug entry + smoke ARB: keep per debt
      **417** (post-v1 Settings / localisation Cap).
      — **D2** (`#if DEBUG` native test helpers) / **D3** (other Dart
      `debugPrint`): not required this phase.
      **Do not** delete product `library_smoke/*_providers` composition
      seams under the smoke folder name.
      — work `0c921fa` + `a00b86a`; B1 deleted, B2–B4 kept; notes
      `docs/acceptance/cap31-31.5-notes.md`
- [x] 31.6 Competitor-codename full-repo scan
      (**after** 31.1–31.5 complete — scan near-final tree, not mid-Cap;
      ARB / comments / code strings / docs; Release-visible first)
      Scope (owner 2026-10-01): files in `git ls-files` only (local
      agent-rule paths are not tracked); text files only; English terms
      match whole words, case-insensitive. Terms: competitor names,
      bundle IDs, Instruments process tokens and AI tool / company
      names from the local term list in
      `docs/private/competitor-codenames.md` ("31.6 scan term list");
      an AI tool / company name counts only where it means the tool or
      company, not a generic technical word. Output is a
      read-only list (path + line + context); no replace or delete
      before owner approval per hit. Commit-history scope: commit
      messages and historical file contents across every branch and tag
      that would become public (at least `main` and `spike/poc`); hits
      go in a separate read-only, not-handled list (no history rewrite).
      — work `356d95a` + `b5bfadd`; 16 current-file hits replaced or
      removed (none Release-visible); local agent-rules ignore moved to
      `.git/info/exclude`; history list not handled; notes
      `docs/acceptance/cap31-31.6-notes.md`
- [x] 31.7 Light Release smoke + Cap close-out
      (Release `3482826`, one full pass each on i17 and Kafka; 11-row
      matrix incl. left-swipe add and zh-Hans on Kafka — all PASS;
      full `flutter test` +1317 PASS; no findings in the matrix; the
      B-layer probe teardown decision was settled in 31.5)
      — docs (this commit); notes `docs/acceptance/cap31-31.7-notes.md`

Docs close-out (notes + STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-061 … ADR-071 Accepted (061 title token split; 062
system-only language; 063 Live motion-end fallback; 064 still share
without location; 065 still render; 066 remount shell-gate clear; 067
file-content read ban; 068 video handoff; 069 accent fill text
pairing; 070 iPhone-only v1; 071 long-press replay failure feedback).
Known debt during Cap 31 (mechanical diff of the STATE Known debt
table, Cap 30 close `9bf9a36` → Cap 31 close):
- Logged in Cap 31: **482** (31.1), **484** (31.2b), **486** / **487**
  (31.3), **483** (31.4), **488** / **489** (31.4a) — Accepted (phase);
  **485** (31.2c) — Closed.
- Closed by Cap 31: **397**, **406**, **418**, **420**, **436**,
  **441**, **480** (plus **485** above).
- Accepted (phase) in Cap 31: **403a**, **407**, **422**, **424**,
  **428**, **432**, **452**, **456a**, **457**, **476**, **478**,
  **481**.
- Accepted (permanent) in Cap 31: **405**, **471**.


## MVP v1 pre-submission hardening (Cap 32) — completed 2026-10-06

Contract: steps 1–3 of the linear v1 submission sequence (4–5 Cap 33,
6–8 Cap 34): in-app Privacy Policy entry and export-compliance key,
private submission files, sqlite3 privacy manifest, published privacy
and support pages, Release device check, code commits and push, archive
of the pushed HEAD. No new product behaviour beyond the Privacy Policy
row.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 32.1 Agent prepares everything; owner single review (step 1)
      (Settings About "Privacy Policy" row opening `kPrivacyPolicyUrl`
      in external mode; `ITSAppUsesNonExemptEncryption` false; private
      submission files incl. the debt 484 wording check; sqlite3 privacy
      manifest patch; ADR-072 draft)
      — no work commit of its own; the code landed in 32.3
- [x] 32.2 Owner publishes `waketok-site` (step 2)
      (privacy and support pages live; private-window check, no `[TBD]`
      or `TODO`)
      — work `waketok-site` `3687716` + `32bdc14` + `130c28b`
      (separate repo)
- [x] 32.3 Release device check, code commits and push, archive (step 3)
      (five checks passed on i17 and iPhone 13 Pro; owner signed off the
      sqlite3 privacy manifest; pushed HEAD `1ae7f42` archived in Xcode
      on 2026-10-06 as build 1.0.0 (1); version, build, export key,
      bundle ID, `codesign --verify --deep --strict`, the sqlite3
      `PrivacyInfo.xcprivacy` and every embedded framework's signature
      (Apple Development, team `4Q8L7G42S5`) checked; uploaded the same
      day)
      — work `eadb127` (animated-still fix, ADR-073) + `3cac032`
      (privacy link, export key, ADR-072) + `72cb4f4` (sqlite3 privacy
      manifest, ADR-074) + `18cea42` (privacy row icon); docs `6bac055`
      + `a093651`; after `18cea42` only docs, README and the pubspec
      description changed (`7654120`, `0c84b03`)

Archive note (32.3): a `flutter build ios --release --no-codesign` run,
used to switch back from the screenshot entry point, left ad-hoc signed
native-asset frameworks in `build/native_assets/ios/`. A later signed
build reused them and the device refused `objective_c.framework`
("invalid signature"); `codesign --verify --deep --strict` on the Mac
still reports ad-hoc as valid. Fix: `flutter clean`, then a signed
`flutter build ios --release`; no code change. The archive check now
also lists the signature of every framework under `Frameworks/` (no
`Signature=adhoc`). The upload warned that the archive has no dSYM for
`objective_c.framework` and `sqlite3.framework` (Flutter native assets
ship none); crashes inside those two frameworks stay unsymbolicated.

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: ADR-072 … ADR-074 Accepted (2026-10-03) (072 Privacy
Policy link and export key; 073 animated stills keep original bytes in
the Layer 2 temp; 074 sqlite3 privacy manifest build phase).
Known debt during Cap 32 (mechanical diff of the STATE Known debt
table, Cap 31 close `f01cc08` → Cap 32 close): no rows added or closed;
**416** Picks it up moved to the Cap 34 in-review list; **484** Picks it
up records the Cap 32.1 check.

## TestFlight internal testing and release-candidate validation (Cap 33) — completed 2026-10-07

Contract: steps 4–5 of the linear v1 submission sequence (1–3 Cap 32,
6–8 Cap 34): upload build 1.0.0 (1) to TestFlight, the ITMS email
window, the ASC forms that do not wait for Cap 34, a quick check of the
TestFlight build and the review recording. Owner executes distribution
and ASC; no code change.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 33.1 Upload to TestFlight, ITMS email window, ASC forms (step 4)
      (build 1.0.0 (1) from archive `1ae7f42` uploaded 2026-10-06;
      processing complete, no Missing Compliance; no ITMS email in the
      30-minute window; ASC App Information, App Privacy, Pricing and
      Availability, and the version-page fields not deferred to Cap 34
      saved. Available in 147 countries or regions: all except China
      mainland and the 27 EU member states; new App Store regions are
      not added automatically. DSA status (owner self-assessment,
      2026-10-06): "not a trader" — the app is free with no ads or
      in-app purchases, and Apple's guidance treats a developer not
      distributing in the EU as not acting as a trader. ASC asks for
      the status at submission even without the EU, so the
      account-level declaration is a Cap 34 step 6 action. The EU
      stays excluded in v1. Re-assess before adding EU availability,
      introducing monetisation, or after a relevant business-status
      change. Not offered on Apple silicon Mac or Apple Vision Pro
      (owner decision; iPhone-only v1, ADR-070; can be turned on later
      without a new build))
      — no work commit; docs `61a4616`
- [x] 33.2 TestFlight build quick check and review recording on i17
      (step 5)
      (TestFlight build 1.0.0 (1) installed over the earlier Release
      install on i17; five checks passed: installs; launches; the
      privacy row opens the page in Safari; Saved pools opens with Full
      access; Limited access shows the empty panel with none selected
      and the selected items after a full close and reopen. The review
      recording was made in Full access instead of the planned Limited
      access (owner decision: only Full access can show pools,
      Favourites and the WakeTok album): fresh TestFlight install,
      2:19, silent, every step normal; kept privately for the Cap 34
      attachment)
      — no work commit

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: none new; ADR-070 (iPhone-only v1) behind the Mac and
Vision Pro choice.
Known debt during Cap 33 (mechanical diff of the STATE Known debt
table, Cap 32 close `64f0260` → Cap 33 close): no rows added or closed.

## App Store metadata, screenshots, privacy disclosures, submission, and release verification (Cap 34) — completed 2026-10-09

Contract: steps 6–8 of the linear v1 submission sequence (1–3 Cap 32,
4–5 Cap 33): declare the DSA status, upload the store assets and copy,
submit build 1.0.0 (1), handle App Review, verify the release and add
the App Store link to the README. v1 ships English only for the store
page and the privacy and support pages. Owner executes submission; the
agent prepares assets only; no code change.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 34.1 Declare "not a trader", upload assets and copy, select the
      build, submit (step 6)
      (submitted 2026-10-07; account-level "not a trader" declaration;
      six captioned screenshots — 1206x2622 in the required Dynamic
      Island medium display slot, 1320x2868 in the optional large
      display slot; listing copy, review notes and the review
      recording (accepted as uploaded); build 1.0.0 (1). The
      screenshots were simulator debug captures made with licensed
      demo media; the hero image was a composite. The on-device
      TestFlight capture planned in Cap 33 step 5 was not used, and
      the Cap 33 snapshot does not say so. The required
      pre-submission private-window check of the privacy and support
      URLs was not recorded; both pages were rechecked signed-out
      after submission on 2026-10-07 and loaded with no `[TBD]` or
      `TODO`)
      — no work commit
- [x] 34.2 Review period (step 7)
      (App Review returned one Guideline 2.1 information request on
      2026-10-07. The owner updated i17 to iOS 27.0.1, reinstalled
      build 1.0.0 (1) from TestFlight and re-ran the TestFlight
      checks, attached a new physical-device recording that starts
      from the Home Screen, repeated the six answers in Review Notes
      and the Resolution Center reply, and resubmitted the same binary
      on 2026-10-08; no new build. In-review items: iOS 18 simulator
      smoke and small-screen check on one iPhone SE (3rd generation)
      iOS 18.0 simulator (debt **416** Closed); one finding moved to
      the v1.0.1 update. The empty-state Action Column dim widget test
      already existed (`T-19.8-entry`, `W-25.3-2`, `W-24.3-2`,
      `W-26.4b-3`). The Full-access empty state was verified ("No
      items in this source."); refresh after adding photos remained
      unverified at close-out)
      — no work commit
- [x] 34.3 Release and close-out (step 8)
      (approved; automatic release; store page live by 2026-10-09 —
      opened by the owner in the App Store app and a browser, and by a
      signed-out request from the development Mac; App Store link
      added to the README)
      — no work commit

Docs close-out (STATE + PHASE_HISTORY + README link): (this commit)

Related ADR: none new.
Known debt during Cap 34 (mechanical diff of the STATE Known debt
table, Cap 33 close `21a92b5` → Cap 34 close): debt **416** Closed
(`3004137`); no rows added.

## Publish the repository as source-available, all rights reserved — completed 2026-10-10

Contract: publish the repository for review under all rights reserved
(not an open-source release) after v1.0.0 is live and the owner
completes the pre-public checks. The owner changes repository
visibility; no code change. No numbered phases were approved for this
capability; the list below records the work as it happened.

- 2026-10-09 — post-v1 roadmap published in STATE and README
      — `0bc7406`
- 2026-10-09 — personal and commercial context trimmed from completed
      PHASE_HISTORY entries (owner-approved exception; STATE Project
      facts) — `c812f0f`
- 2026-10-09 — `spike/poc` current-file wording fix — `7ce5fe3`
      (`spike/poc`)
- 2026-10-10 — pre-public check results recorded in debt **419**
      — `097c255`
- 2026-10-10 — obsolete acceptance and reference notes removed
      — `e08077f`
- 2026-10-10 — final pre-public rescan (gitleaks v8.30.1 and the
      commit-message regex screen; results in debt **419**)
      — no commit
- 2026-10-10 — repository visibility changed to Public by the owner
      — no commit

Docs close-out (STATE + PHASE_HISTORY): (this commit)

Related ADR: none new.
Known debt during this capability (mechanical diff of the STATE Known
debt table, Cap 34 close `d16749f` → this close-out): debt **419**
Closed (this commit); debt **433** wording updated (`0bc7406`, still
Closed); no rows added.

## v1.0.1 update (Cap 35) — completed 2026-10-23

Contract: five small fixes ship as v1.0.1, build 1.0.1 (2); each
code phase is a work commit plus a docs commit. The owner uploads,
submits and releases; the agent prepares builds and notes only.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 35.1 Third-party licences page
      (Settings About gains a "Third-party licences" row that opens
      Flutter's `LicensePage`, pushed by the app with a route-local
      en_GB override so the title reads "Licences"; header shows the
      app name only; inline `Icons.arrow_forward_ios` glyph next to the
      title, button semantics; new en / zh-Hans copy. Audit of the
      Release bundle: Dart packages, Flutter engine, plugin native code
      (CocoaPods only, no Swift packages), sqlite3 and the CupertinoIcons
      font are covered by Flutter's generated notices; the Material
      Icons font is not, so its CC BY 4.0 notice is registered at the
      composition root; app icon is owner-designed. Device check on
      iPhone 13 Pro, Release, Light and Dark, en and zh-Hans; ADR-075
      amends ADR-072 D1)
      — work `3a368e5` + `a22ad9a`
- [x] 35.2 iPhone SE permission-button layout
      (button padding 16 horizontal / 12 vertical in
      `permission_page_style.dart`, so the English request label fits
      one line on a 375 pt SE at the default text size; a wrapped label
      is centred (`textAlign` on the label in both pages) and the
      button grows. Both permission pages scroll when content is taller
      than the screen (they overflowed at accessibility text sizes);
      the scroll view is not primary, so a page that fits stays static
      with no drag or bounce. W-35.2-1 to W-35.2-5. Simulators: iPhone
      SE (3rd generation) iOS 26.3 (en and zh-Hans, default to the
      largest accessibility size) and iOS 18.0 (en); iPhone 13 Pro iOS
      26.3 regression unchanged apart from sub-pixel label
      anti-aliasing; iPhone 16 iOS 18.0 request page clears the Dynamic
      Island at large text. Overflow checked with a debugger attached
      (before: 63 px; after: none); label centring measured on
      screenshots, within 1–2 physical pixels. Device: Kafka iOS 26.6,
      Release, English, request and blocked pages: one-line centred
      label, no drag or bounce. Evidence limit: the 375 pt layout is
      proven on simulators only (no SE device), and the iOS 18.0 checks
      have no device comparison)
      — work `62ef098`
- [x] 35.2b App name word break at accessibility text sizes
      (on both permission pages the one-word app name split mid-word
      once wider than the page: from the second accessibility size on
      a 375 pt SE, from the third on 390–430 pt iPhones. Fix:
      `PermissionPageStyle.appNameFitted` measures the name at the
      current text size (Bold Text included) and, when it is wider than
      the page, scales its font size and letter spacing down to the
      page width; the name stays a plain one-line `Text` and is
      unchanged when it fits (section 16). The planned `FittedBox` with
      `LayoutBuilder` was dropped with owner OK: the 35.2 scroll shell's
      `SliverFillRemaining` asks for intrinsic heights, which
      `LayoutBuilder` cannot answer and `FittedBox` reports at the
      unscaled, wrapped size. VoiceOver reads one "WakeTok" element; its
      frame is the one-line text box across the page width. W-35.2b-1
      and W-35.2b-2. Simulators: iPhone SE (3rd generation) iOS 26.3,
      en and zh-Hans, request page at every accessibility size and
      blocked page at the largest: one line, ink inside the page edges;
      iPhone 13 Pro iOS 26.3 at the default size, request and blocked
      pages, en and zh-Hans: pixel-identical to before. Device: Kafka
      iOS 26.6, Release, English, largest accessibility size with Bold
      Text: request and blocked pages one line, VoiceOver reads the name
      once with a one-line frame, licences page header one line.
      Evidence limit: the licences page header was checked on the
      390 pt device only; on a 375 pt SE it is an estimate (fits with
      about 20 pt to spare))
      — work `2e5f566`
- [x] 35.2c App text ignores the iOS text size and Bold Text settings
      (debt **490**, closed; found 2026-10-11 during the 35.2b device
      check: at the largest accessibility text size the Browse top bar
      labels overlapped, the bottom bar labels clipped at different
      sizes, and the date and loading text overlapped; present since
      v1.0.0. Cause: every `Text` followed the system text size and
      Bold Text while the layout uses fixed point sizes. Baseline: the
      iOS default text size (Large, text scale 1.0) with Bold Text off
      (ADR-076; `media-chrome-layout-notes.md` section 18). Fix:
      `appRootBuilder` in `MaterialApp.builder` turns off text scaling
      and the framework Bold Text for every page, dialog, half sheet
      and overlay; no token or theme change; no change at the default
      size. iOS Bold Text still draws Latin letters and digits about one
      weight step heavier, and wider, at the same size and position; the
      system font is fixed when the app process starts (Flutter engine,
      flutter/flutter#162804; debt **491**). The 35.2 and 35.2b code
      stays: `appNameFitted` is inactive at runtime; the 35.2 centred
      wrapped button label still applies when Bold Text wraps it. The
      shared permission UI test harness keeps the previous builder
      unless `appTextBaseline` is set, so no closed-Cap test changed.
      Out of scope: Display Zoom, Smart Invert, colour filters and
      system screens (Photos prompt and picker, share sheet).
      W-35.2c-1, W-35.2c-2. Acceptance: at the largest accessibility
      size pixel-identical to the default size; with Bold Text added no
      overflow or overlap. Simulator: iPhone SE (3rd generation) iOS
      26.3, en and zh-Hans, real photos and a video; Browse photo with
      date text, the Order half sheet, the newest item and Settings
      pixel-identical at the largest accessibility size; the video
      differs only in playback time, progress and decode noise; with
      Bold Text no overflow or overlap (Chinese glyphs unchanged); at
      the default size pixel-identical to the previous build. Device:
      Kafka (iPhone 13 Pro, iOS 26.6), Release, English, launched with
      the largest accessibility size and Bold Text on: permission page,
      first-launch tips, Browse photo and video, top bar menus and a
      toast, half sheets, a dialog, Settings, licences page and Build a
      Pool, no overflow or overlap. Bold Text off (owner re-check
      2026-10-12): turned off while the app runs, the text stays bold;
      after a force quit and reopen it is back to regular weight. App
      Store Connect App Accessibility has never been configured (owner
      checked 2026-10-11), so v1.0.1 withdraws no Larger Text claim.
      Evidence limit: zh-Hans was checked on the simulator only; with
      Bold Text the 375 pt layout was checked on the simulator only
      (Kafka is 390 pt))
      — work `98c7e77`
- [x] 35.3 Single-item vertical-feed rubber-band scrolling
      (with one item in the queue (a one-item pool or Limited
      selection) a vertical drag did not move the feed: one page has
      no scroll extent, so the default physics refused the drag;
      present since v1.0.0. Fix: when not magnified, the feed
      `PageView` uses `AlwaysScrollableScrollPhysics` for every queue
      length (ADR-077); two or more items unchanged (page snap,
      W-35.3-6); a soft delete from two items to one keeps the same
      scroll position (W-35.3-8); magnification still locks the feed.
      Chrome stays visible during the rubber band, as on a multi-item
      first-item pull-down. Debt 458 note. W-35.3-1 to W-35.3-8.
      Device: i17 (iPhone 17, iOS 27.0.1), Profile, installed with
      Xcode 26.3. (a), (b) and the single-item gesture regressions on
      both one-item setups: a one-photo Limited selection and a
      one-item pool built with Build a Pool; (c) on a fresh install
      with a one-photo Limited selection only (`<1>` shows once, on
      the first ready Browse item, before any pool can exist).
      (a) Still, video and Live spring back to the same item
      in both directions, slow drag and fling, with no endless-round
      advance; video keeps playing; Live does not replay. (b) A
      magnified still or video does not move the feed. (c) The rubber
      band does not end Cap 30 `<1>` early; `<1>` ends on its 2 s
      timer, `<2>` follows, and the guide neither stalls nor skips a
      step. Single-item gestures, multi-item paging, Limited add and
      remove, and soft delete regressions passed. (c) was not deferred
      to 35.4)
      — work `c466f2d`
- [x] 35.4 Release candidate and TestFlight
      (`pubspec.yaml` bumped to 1.0.1+2 (work `94bf4d4`).
      `flutter clean` removed the gitignored `Generated.xcconfig`;
      the first Xcode Archive failed; `flutter pub get` (and
      `pod install`) restored it with no committed code or dependency
      change; Archive of HEAD `94bf4d4` then produced 1.0.1 (2).
      Read-only archive checks passed: identity 1.0.1 / 2 /
      `com.dennycgan.waketok`; export key false; `objective_c` and
      `sqlite3` arm64 with iOS platform (not simulator);
      `codesign --verify --deep --strict` OK; no adhoc framework
      signatures; sqlite3 `PrivacyInfo.xcprivacy` present. Owner
      uploaded to App Store Connect; the missing dSYM warnings for
      those two native-asset frameworks are expected (same as Cap
      32). Build status and metadata are under the TestFlight tab
      (Apple no longer has a separate Activity tab): 1.0.1 (2) Ready
      to Submit, internal group. TestFlight build overall check:
      i17 (iPhone 17) passed; Kafka (iPhone 13 Pro) passed — opened
      and used the build; not a per-item Decision 1 checklist)
      — work `94bf4d4`
- [x] 35.5 Submission, App Review, release verification and close-out
      (owner submitted build 1.0.1 (2); App Review completed; version
      1.0.1 live on the App Store by 2026-10-23 — owner confirmed via
      the App Store Connect review-complete email (eligible for
      distribution) and the App Store product page (Version 1.0.1,
      What's New visible, Update offered). README Roadmap and Last
      reviewed updated; PHASE_HISTORY snapshot)
      — no work commit

Docs close-out (STATE + PHASE_HISTORY + README Roadmap): (this commit)

Related ADR: ADR-075 Accepted (in-app third-party licences page,
Material Icons notice); ADR-076 Accepted (app text at the iOS default
text size, Bold Text off — debt **491**); ADR-077 Accepted (one feed
physics type for every queue length, single-item rubber band).
Known debt during Cap 35 (mechanical diff of the STATE Known debt
table, Cap publish close → Cap 35 close): debt **490** Closed (by Cap
35.2c); debt **491** Accepted (phase); no other rows added.

## Cap 36 — Mute — completed 2026-12-22

Contract: in-app Mute toggle at Action Column index 3, above the album
icon. With Mute on, video and Live Photo play without sound and other
apps' background audio keeps playing, on the speaker and on AirPods.
With Mute off, behaviour stays as before. Mute persists across launches
and defaults to unmuted. ADR-078.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

The separate device probe was cancelled, and no spike branch was
created. After the rule that the session stays unchanged while no video
is playing was locked, the remaining probe questions were documented
behaviour, existing device results, or guaranteed by the rules. The only
unknown was whether switching from an active `ambient` session to
`soloAmbient` stops other apps' audio. The probe code would have been
almost the same as the production implementation, so it was not worth
writing twice. That unknown was checked on device in 36.1 step 1.

- [x] 36.1 Mute implementation — audio session, persistence, and the
      Action Column icon.
      (Step 1: Host-side `WakeTokAudioSession` owns the audio session
      for video and Live Photo playback; session check before all three
      `player.play()` paths; production Mute icon at index 3. iPhone 13
      Pro: turning Mute off while the video played stopped the podcast
      immediately; pausing the video and then turning Mute off left the
      podcast playing until video playback resumed. Both passed without
      `setActive(true)`. Step 2: persistence under
      `waketok.cap36.muted`, read before `runApp`; `sharedMuteProvider`
      moved to `lib/features/main_browse/`; VoiceOver labels in English
      and Simplified Chinese; layout notes; automated tests; separate
      session file with injectable category access. Final icon: Mute off
      `CupertinoIcons.speaker_1`, Mute on `CupertinoIcons.speaker_slash`,
      size 36; the whole button is shifted 1.5pt to the right so the
      icon, hit area and tap ripple stay concentric.)
      — work `fe64bd1`
- [x] 36.2 Device acceptance and close-out
      (owner: Cap 36 functional acceptance and icon visual acceptance
      passed on iPhone 13 Pro and iPhone 17.
      Small-screen layout was checked by calculation from the layout
      constants at 375 x 667, not on a simulator: the four icons clear
      the top controls by about 200pt. The centred swipe hints can reach
      under the edge of the Mute icon while they are visible (about 2
      seconds); by calculation the hint text stays clear, and taps pass
      through. Accepted, no layout change. First-install default unmuted
      is covered by automated tests.
      After `RunnerTests`, a
      device build embedded simulator builds of `objective_c.framework`
      and `sqlite3.framework` from `build/native_assets/ios/`, and
      installation failed with an invalid signature. `flutter clean`
      and a new `flutter build ios --profile` fixed it; all frameworks
      were then arm64 for iOS. Later device builds check that every
      framework is arm64 for iOS before installation.)
      — work `fe64bd1`

Docs close-out (STATE + PHASE_HISTORY + DECISIONS): (this commit)

Related ADR: ADR-078 Accepted (Mute silences WakeTok audio and lets
other apps' audio continue); ADR-019 Decision 9 narrowly supplemented by
ADR-078; ADR-032 Decision 5 (transition mute stays separate from the
user Mute preference).
Known debt during Cap 36: no rows added.

## Cap 37 — File name in the "…" half-sheet — completed 2026-12-22

Contract: the Action Column "…" half-sheet shows a File name block
between the zero-height Location slot and File size. It shows the
current item's name without its extension, matching the iOS Photos info
page. The naming rule is the reusable Swift function
`AssetDisplayFileName`, for later use by the lock-screen player of the
listen-to-videos feature. Lock screen is out of this Cap. ADR-079.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 37.1 Implementation
      (Naming rule: photos and Live Photos use the `.photo` resource;
      videos use the `.video` resource; edited items keep the original
      resource; only the last extension is removed, and only when it is
      a system-declared file type; nil or empty name or missing resource
      returns nil. Separate Pigeon method `requestPresentationFileName`
      returns `String?`, called once when "…" opens; resource metadata
      is read off the main thread; no download, no cache, no Layer 2
      refresh. UI: title `File name` / `文件名`; one line with trailing
      ellipsis; blank while loading; "—" when unavailable or failed.
      Order: Location → File name → File size → Saved time → Add to
      Album → Delete. Existing Cap 24 / Cap 26 half-sheet assertions
      unchanged. Full `flutter test`: 1385 passed, 0 failed. Full
      `RunnerTests`: 130 passed, 0 failed. 375×667 simulator check,
      zh-Hans UI, video named with mixed Chinese and English: passed;
      File name, File size, Saved time, Add to Album and Delete all
      shown; file name shown as `旅行 Trip 东京 Vol.1`; sheet height
      332pt; content did not scroll.)
      — work `779722e`
- [x] 37.2 Device acceptance and close-out
      (owner: device acceptance passed on iPhone 13 Pro (iOS 26.6) and
      iPhone 17 (iOS 27.2.1).)
      — work `779722e`

Docs close-out (STATE + PHASE_HISTORY + DECISIONS + reference notes):
(this commit)

Related ADR: ADR-079 Accepted (file name in the "…" half-sheet; naming
rule; separate request; row order); ADR-052 Decision 7 (row order
narrowly revised by ADR-079).
Known debt during Cap 37: no rows added.

## Cap 38 — Reset the current list — completed 2026-12-30

Contract: a button beside the Browse Order title reads the photo library
again, rebuilds the current list in the order selected in the sheet, and
starts from the first item at 0 seconds. Sound stops at the tap. The old
picture stays for about 0.3 seconds, then a black screen with a gold
spinner appears until the list is ready. No Swift or Pigeon change. ADR-081.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 38.1 Design and ADR draft (no code)
- [x] 38.2 Reset path without an entry point
      (New reset controller, `resetCurrentList` on the Browse session, a
      playback hold from the tap until the landing item is activated, and
      Retry through the reset path after a failed reset. Full
      `flutter test`: 1587 passed. Full `RunnerTests`: 131 passed.)
      — work `972dd39`
- [x] 38.3 Order sheet button, waiting state, copy (EN / zh-Hans)
      (During a reset the Order slot, the four Action Column buttons and
      media gestures are disabled, and the old page is hidden from
      VoiceOver. A tap on the media area keeps the first item from
      autoplaying. Full `flutter test`: 1610 passed. Full `RunnerTests`:
      131 passed.)
      — work `0916435`
- [x] 38.4 Order rule fix, device check and close-out
      (Reset first discarded an order that was selected but not confirmed;
      the owner found this on device. Reset now applies the selected order
      and keeps it if the reset fails. Full `flutter test`: 1613 passed;
      `RunnerTests` not run again, no Swift change.)
      — work `fe1a313`

Device check (owner, 2026-12-30, clean Profile build with the fix):

| Step | iPhone 13 Pro | iPhone 17 |
|---|---|---|
| Newest: a video just recorded is the first item after a reset | passed | passed |
| Select another order, do not Confirm, reset: the list and the Order slot use it | passed | passed |
| Reset on the first item in mid-play: the same video starts at 0 seconds | passed | passed |
| Pause, then reset: the first item plays | passed | not done |
| Sound stops at the tap | passed | not done |
| Reset, then go to Settings and return: the first item starts at 0 seconds | passed | not done |
| Reset, then lock the phone and return: silent while locked; the first item starts at 0 seconds | passed | not done |

Not checked on a device; automated tests only:
- During a reset: tap, swipe and long-press on the media area, the Action
  Column buttons and the Order slot, switching the source, and opening
  Create. On iPhone 17 a reset finished too fast to do these by hand.
- Newest or oldest order across several sources.
- A source album deleted in Photos. The tests cover a failed library read
  and Retry, not a real deletion.
- A first item that is only in iCloud.
- VoiceOver labels and announcements, and the Chinese UI.
- Bold Text. The tests use text scaled to 1.15 in its place.

Reset time on iPhone 17, in milliseconds, median / maximum. Measured before
the order rule fix, with a local measurement build that was not committed.
"List ready" is from the tap to the new list; "picture ready" is from the
tap to the first item being ready to show.

| List | Order | Resets | List ready | Picture ready |
|---|---|---|---|---|
| About 7,700 items, one source | Shuffle | 16 | 159 / 165 | 307 / 324 |
| About 7,700 items, one source | Newest | 7 | 158 / 159 | 299 / 307 |
| 4 items, two sources | Shuffle | 11 | 33 / 40 | 182 / 193 |

iPhone 13 Pro: no measured times. By eye, resetting All showed the black
screen with the gold spinner for about 2 seconds.

Docs close-out (STATE + PHASE_HISTORY + DECISIONS + reference notes):
(this commit)

Related ADR: ADR-081 Accepted (reset through its own Session path). It
supplements or narrows ADR-024, ADR-040, ADR-048, ADR-055, ADR-056,
ADR-058 and ADR-078; see their Status lines.
Known debt during Cap 38: **493** added (Open).

## Cap 39 — Listen mode: native background playback and lock-screen controls — completed 2026-12-30

Contract: with a Debug / Profile entry, the user can enter Listen mode on a
chosen list of videos, keep hearing them on the Lock Screen and in the
background, change tracks with system remote commands, and leave Listen
mode without leaving unexpected remote handlers. Separate Listen Pigeon
API (Dart + Swift only). Android keeps the capability off. ADR-082.
Legend: [x] done  [~] in progress  [ ] todo  (blocked) noted inline

- [x] 39.1 Device probe
      (Throwaway code on a spike branch, not on `main`. Passed on
      iPhone 13 Pro, iOS 26.6, and iPhone 17, iOS 27.2.1.)
- [x] 39.2 Design and Listen Pigeon contract
      (ADR-082 draft in the Cap 39 design note; architecture and
      two-machine rule updates; `pigeon/waketok_listen_api.dart` with
      Dart and Swift outputs only.)
      — work `6bf144f`
- [x] 39.3a Playback engine
      (`ListenModeService`, playlist, asset loader, audio-session
      Listen path, Host isolation for video and Live Photo, headphone
      disconnect and interruption pause. `ListenModeServiceTests` and
      related suite green before commit.)
      — work `5fcafdb`
- [x] 39.3b Lock-screen controls, debug entry and device acceptance
      (`UIBackgroundModes` audio, Now Playing and remote commands,
      Dart gateway and Unsupported repository, Debug / Profile Settings
      entry and listen debug page. Full `flutter test`: 1625 passed.
      Full `RunnerTests`: 164 passed.)
      — work `8d33c27`
- [x] 39.3 close-out probe log (debug / Profile only)
      (After two seconds in the background while Listen mode is on,
      log whether `nowPlayingInfo` is empty, rate, registered command
      count and `isOtherAudioPlaying`; interruption lines include
      reason when present. Compiled out of Release. `ListenModeServiceTests`:
      19 passed.)
      — work `e8d9127`, `918b924`

Probe conclusions (39.1):
- After the queue runs empty, an asset that becomes ready within about
  31 seconds of background time can start automatically.
- On iOS 27, fully pulling down Notification Centre puts the app in the
  background.

Device check (owner, 2026-12-30, Profile builds of Cap 39.3):

| Step | iPhone 17 | iPhone 13 Pro |
|---|---|---|
| Lock Screen continuous play across rounds | passed | passed |
| Previous / next / pause / play on the Lock Screen | passed | passed |
| Headphone disconnect does not route sound to the speaker | disconnected only while already paused | passed (disconnected while playing) |
| Interruption while Listen mode is on | passed | not done |
| Exit, enter again, Lock Screen controls still work (several cycles) | passed | passed |
| After exit, Browse video has sound | passed | passed |

Not checked on a device; left for later Caps or automated coverage:
- Phone call interruption (code pauses on interruption began; no
  auto-resume — Cap 41).
- Lock Screen scrub / seek.
- Entering and leaving Listen mode while the Mute preference is on.
- Real iCloud download on iOS 27.
- Recovery from the Lock Screen after the queue has been empty for more
  than about 31 seconds.

There was one uncertain report of a missing Lock Screen card while audio
played. Afterwards, on iPhone 17 in the same process, one headphone
disconnect and six exit→enter→lock cycles did not reproduce it, so the
existing shared-center wiring was kept and no debt row was added. A
temporary A/B/C Now Playing spike (`spike/cap39-nowplaying`) compared
recovery approaches; B and C were not adopted. No playback or Lock Screen
behaviour change on `main` beyond the debug-only probe log.

Docs close-out (STATE + PHASE_HISTORY + DECISIONS):
(this commit)

Related ADR: ADR-082 Accepted (one native Listen playback service). It
supplements or narrows ADR-002, ADR-006, ADR-009, ADR-026, ADR-040 and
ADR-078; see their Status lines.
No debt added during Cap 39.
