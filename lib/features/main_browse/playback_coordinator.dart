import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:waketok/domain/playback/playback_intent.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/domain/playback/playback_repository.dart';
import 'package:waketok/features/main_browse/feed_media_request_gate.dart';
import 'package:waketok/features/main_browse/playback_activation_source.dart';

/// Cap 18.3 / ADR-040: sole Dart exit for effective [PlaybackRepository.play]
/// and [PlaybackRepository.pause] after [PlaybackRepository.setPlaybackIntent].
///
/// Cap 18.4: extends [ChangeNotifier] so UI can rebuild on intent /
/// foreground-lifecycle changes without Host runtime observe (18.2).
///
/// Cap 28.4 / ADR-058: [PlaybackActivationSource.settingsResume] preserves
/// playhead + pause intent; never inferred from generation deltas. When the
/// 1+1 player was released while Settings was open, resume seeks to the
/// leave-time latch (runtime snapshot) — ADR-023 D6 only covers a still-
/// pooled same-asset player, not durable playhead after eviction.
class PlaybackCoordinator extends ChangeNotifier {
  PlaybackCoordinator({
    required PlaybackRepository playback,
    Stream<String> systemStops = const Stream.empty(),
  })
      : _playback = playback {
    _runtimeSub = _playback.runtimeEvents.listen(_onRuntimeEvent);
    _systemStopSub = systemStops.listen(_onSystemStop);
  }

  final PlaybackRepository _playback;
  Future<void> _chain = Future<void>.value();
  StreamSubscription<PlaybackRuntimeEvent>? _runtimeSub;
  late final StreamSubscription<String> _systemStopSub;
  bool _disposed = false;

  String? _lastIntentSyncAssetId;
  int? _lastIntentSyncDisplayGeneration;
  bool _userIntentWantsPlay = true;
  bool _isForegroundLifecycle = true;

  /// Last Host runtime tick (scrubber / observe). Used to latch Settings leave.
  String? _lastRuntimeAssetId;
  double? _lastRuntimePositionSeconds;

  /// Snapshotted on Browse→Settings; consumed on [settingsResume] become-current.
  String? _settingsLeaveAssetId;
  double? _settingsLeavePlayheadSeconds;

  /// Cap 38: advances when the list reset hold begins and ends. A queued
  /// operation from an older epoch may only pause.
  int _listResetEpoch = 0;
  bool _listResetHeld = false;

  /// Cap 40 §3.5: Listen hold. Stricter than the list-reset hold — while held,
  /// queued Browse ops return without emitting pause/play/seek.
  int _listenEpoch = 0;
  bool _listenHeld = false;

  /// The new list waiting for its first activation, by session round epoch.
  int? _listResetLandingRoundEpoch;
  bool _listResetLandingPaused = false;

  /// Display generation of a landing item that must not autoplay.
  int? _pausedLandingGeneration;

  bool get userIntentWantsPlay => _userIntentWantsPlay;

  /// Cap 38: true from the reset tap until the landing item is activated (or
  /// the reset ends without one). Nothing may start playback meanwhile.
  bool get isListResetHeld => _listResetHeld;

  /// Cap 40: true from Listen enter (pause then lock) until Feed releases it
  /// after a restore exit's first frame, or until an immediate release path
  /// (arm failure / discard / no-videos / empty).
  bool get isListenHeld => _listenHeld;

  bool get hasPendingListResetLanding =>
      _listResetHeld && _listResetLandingRoundEpoch != null;

  /// Whether [displayGeneration] is a reset landing the user paused in
  /// advance. Live Photo autoplay does not go through this coordinator, so
  /// the Feed asks.
  bool isPausedListResetLanding(int? displayGeneration) =>
      displayGeneration != null &&
      displayGeneration == _pausedLandingGeneration;

  /// Any other activation ends the landing's one-time no-autoplay mark.
  /// Generations restart with a new Feed State, so it must not linger.
  void clearPausedListResetLanding() {
    _pausedLandingGeneration = null;
  }

  bool _listenAllows(int listenEpoch) =>
      !_listenHeld && listenEpoch == _listenEpoch;

  bool _mayDrivePlayback(int resetEpoch, int listenEpoch) =>
      _listenAllows(listenEpoch) &&
      !_listResetHeld &&
      resetEpoch == _listResetEpoch;

  /// Cap 38 stale ops may still pause; Cap 40 Listen hold must not.
  bool _mayEmitPauseWhenBlocked(int listenEpoch) => _listenAllows(listenEpoch);

  void _clearListResetLanding() {
    _listResetLandingRoundEpoch = null;
    _listResetLandingPaused = false;
  }

  /// Stop sound now and keep every page from starting it again.
  void beginListResetHold() {
    _listResetEpoch += 1;
    _listResetHeld = true;
    _clearListResetLanding();
    _pausedLandingGeneration = null;
    // Not queued: a scrub seek may occupy the queue for up to 0.9 s.
    unawaited(_playback.pause().catchError((_) {}));
    unawaited(onLeaveCurrent().catchError((_) {}));
  }

  /// End the hold without a new list to activate.
  void releaseListResetHold() {
    if (!_listResetHeld) {
      return;
    }
    _listResetEpoch += 1;
    _listResetHeld = false;
    _clearListResetLanding();
  }

  /// Cap 40 §3.5: pause Browse once, then lock so old pages cannot pause the
  /// handed-off / Listen player. Call before [ListenRepository.arm].
  void beginListenHold() {
    // Not queued: same reason as [beginListResetHold].
    unawaited(_playback.pause().catchError((_) {}));
    _listenEpoch += 1;
    _listenHeld = true;
  }

  /// Cap 40 §3.5: release the Listen hold (arm failure / discard / no-videos /
  /// empty, or Feed post-frame after a restore exit). Bumps epoch so queued
  /// Browse ops from the held period are abandoned without emitting pause.
  void releaseListenHold() {
    if (!_listenHeld) {
      return;
    }
    _listenEpoch += 1;
    _listenHeld = false;
  }

  /// Write Browse intent while Listen-held (exit result or Create pause).
  void setListenExitIntent({required bool wantsPlay}) {
    _setUserIntentWantsPlay(wantsPlay);
  }

  /// The reset published its result. Drops saved positions and writes the
  /// play intent. With a [landingRoundEpoch] the hold stays until
  /// [activateListResetLanding]: the pool is already empty, so a late play
  /// from the old page would become a pending play for the new video.
  void commitListReset({
    required int? landingRoundEpoch,
    required bool pausedByUser,
  }) {
    _clearSettingsLeaveLatch();
    _lastRuntimeAssetId = null;
    _lastRuntimePositionSeconds = null;
    if (landingRoundEpoch == null) {
      releaseListResetHold();
      _setUserIntentWantsPlay(true);
      return;
    }
    _listResetLandingRoundEpoch = landingRoundEpoch;
    _listResetLandingPaused = pausedByUser;
    _setUserIntentWantsPlay(!pausedByUser);
  }

  /// The Feed activated the current item of the first list shown after a
  /// commit. Ends the hold. If [roundEpoch] is another list (source switch or
  /// access rebuild in between), the pause made during the reset is dropped.
  ///
  /// Called during build, so it must not notify listeners synchronously.
  void activateListResetLanding({
    required int roundEpoch,
    required int displayGeneration,
  }) {
    if (!hasPendingListResetLanding) {
      return;
    }
    final paused =
        _listResetLandingPaused && roundEpoch == _listResetLandingRoundEpoch;
    releaseListResetHold();
    if (paused) {
      _pausedLandingGeneration = displayGeneration;
    } else if (!_userIntentWantsPlay) {
      _userIntentWantsPlay = true;
      scheduleMicrotask(() {
        if (!_disposed) {
          notifyListeners();
        }
      });
    }
  }

  bool get isForegroundLifecycle => _isForegroundLifecycle;

  /// When [onLeaveForeground] ran before L2 surface-ready, resume epoch sync
  /// may miss; call before [onVideoBecomeCurrent] if binding is [resumed].
  void reconcileAppForegroundResumed() {
    _setForegroundLifecycle(true);
  }

  String? get lastIntentSyncAssetId => _lastIntentSyncAssetId;

  @visibleForTesting
  int? get lastIntentSyncDisplayGeneration =>
      _lastIntentSyncDisplayGeneration;

  @visibleForTesting
  double? get debugSettingsLeavePlayheadSeconds =>
      _settingsLeavePlayheadSeconds;

  @visibleForTesting
  String? get debugSettingsLeaveAssetId => _settingsLeaveAssetId;

  @override
  void dispose() {
    _disposed = true;
    unawaited(_systemStopSub.cancel());
    unawaited(_runtimeSub?.cancel());
    _runtimeSub = null;
    super.dispose();
  }

  void _onRuntimeEvent(PlaybackRuntimeEvent event) {
    final id = event.currentItemIdentifier;
    if (id.isEmpty || _listResetHeld || _listenHeld) {
      return;
    }
    _lastRuntimeAssetId = id;
    final sec = event.playbackPositionSeconds;
    if (sec.isFinite && sec >= 0) {
      _lastRuntimePositionSeconds = sec;
    }
  }

  /// Cap 28.4: Browse→Settings — latch playhead for possible player re-prepare.
  void onSettingsLeave({required String? currentAssetId}) {
    if (currentAssetId == null || currentAssetId.isEmpty) {
      _settingsLeaveAssetId = null;
      _settingsLeavePlayheadSeconds = null;
      return;
    }
    _settingsLeaveAssetId = currentAssetId;
    if (_lastRuntimeAssetId == currentAssetId &&
        _lastRuntimePositionSeconds != null) {
      _settingsLeavePlayheadSeconds = _lastRuntimePositionSeconds;
    } else {
      // No trusted tick for this asset — Host may still hold playhead if pooled.
      _settingsLeavePlayheadSeconds = null;
    }
  }

  /// Test seam: arm leave playhead without runtime events (player-released case).
  @visibleForTesting
  void debugArmSettingsLeavePlayhead({
    required String assetId,
    required double positionSeconds,
  }) {
    _settingsLeaveAssetId = assetId;
    _settingsLeavePlayheadSeconds = positionSeconds;
  }

  void _setUserIntentWantsPlay(bool value) {
    if (_userIntentWantsPlay == value) {
      return;
    }
    _userIntentWantsPlay = value;
    notifyListeners();
  }

  void _setForegroundLifecycle(bool value) {
    if (_isForegroundLifecycle == value) {
      return;
    }
    _isForegroundLifecycle = value;
    notifyListeners();
  }

  bool _isNewNavigationActivation({
    required String assetIdentifier,
    required int displayGeneration,
  }) {
    return _lastIntentSyncAssetId != assetIdentifier ||
        _lastIntentSyncDisplayGeneration != displayGeneration;
  }

  void _markIntentSynced({
    required String assetIdentifier,
    required int displayGeneration,
  }) {
    _lastIntentSyncAssetId = assetIdentifier;
    _lastIntentSyncDisplayGeneration = displayGeneration;
  }

  Future<void> _enqueue(Future<void> Function() op) {
    final next = _chain.then((_) => op());
    _chain = next.catchError((_) {});
    return next;
  }

  bool _gateStillCurrent(FeedMediaRequestGate? gate, int generation) {
    return gate == null || gate.isCurrent(generation);
  }

  double? _takeSettingsResumePlayhead(String assetIdentifier) {
    if (_settingsLeaveAssetId != assetIdentifier) {
      return null;
    }
    final seconds = _settingsLeavePlayheadSeconds;
    _settingsLeaveAssetId = null;
    _settingsLeavePlayheadSeconds = null;
    return seconds;
  }

  void _clearSettingsLeaveLatch() {
    _settingsLeaveAssetId = null;
    _settingsLeavePlayheadSeconds = null;
  }

  /// Become-current after Layer 2 [load] (and optionally surface-ready).
  ///
  /// [browseCoverOpen]: Cap 21.4b Build cover — suppress the whole navigation
  /// activation (intent reset **and** [startsNewNavigationActivation]) so an
  /// iCloud L1→L2 completion under the cover cannot arm Host pending / play.
  /// Still syncs + pauses so [_markIntentSynced] runs (pop must not look like
  /// a fresh nav activation).
  ///
  /// [activationSource]: Cap 28.4 explicit source. [settingsResume] never
  /// seek0 / force wantsPlay; may seek to leave-time latch after re-prepare.
  /// Cap 40 [listenHandoff] keeps playhead and uses the already-written
  /// intent; it does **not** release the Listen hold (§3.5).
  Future<void> onVideoBecomeCurrent({
    required String assetIdentifier,
    required int displayGeneration,
    required FeedMediaRequestGate displayGate,
    required SystemPlaybackPermission permission,
    required bool muted,
    bool browseCoverOpen = false,
    PlaybackActivationSource activationSource =
        PlaybackActivationSource.navigation,
  }) {
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      final listenHandoff =
          activationSource == PlaybackActivationSource.listenHandoff;
      if (!_mayDrivePlayback(resetEpoch, listenEpoch)) {
        if (_mayEmitPauseWhenBlocked(listenEpoch)) {
          await _playback.pause();
        }
        return;
      }
      final settingsResume =
          activationSource == PlaybackActivationSource.settingsResume;
      final keepPlayhead = settingsResume || listenHandoff;
      final nav = !keepPlayhead &&
          _isNewNavigationActivation(
            assetIdentifier: assetIdentifier,
            displayGeneration: displayGeneration,
          );
      final allowNavActivation =
          nav && _isForegroundLifecycle && !browseCoverOpen;
      if (allowNavActivation) {
        _setUserIntentWantsPlay(!isPausedListResetLanding(displayGeneration));
        _clearSettingsLeaveLatch();
      }
      final resumePlayhead =
          settingsResume ? _takeSettingsResumePlayhead(assetIdentifier) : null;
      await _syncIntentAndPlayback(
        resetEpoch: resetEpoch,
        listenEpoch: listenEpoch,
        assetIdentifier: assetIdentifier,
        displayGeneration: displayGeneration,
        displayGate: displayGate,
        startsNewNavigationActivation: allowNavActivation,
        clearsPendingNavigationActivation: !_isForegroundLifecycle,
        permission: permission,
        muted: muted,
        resumePlayheadSeconds: resumePlayhead,
      );
    });
  }

  /// Lifecycle leave (inactive / paused / hidden / background).
  ///
  /// Mechanical pause only — preserves [userIntentWantsPlay] so a system
  /// interrupt can auto-resume on foreground; user tap pause stays paused.
  Future<void> onLeaveForeground({
    required String assetIdentifier,
    required int displayGeneration,
    required FeedMediaRequestGate displayGate,
  }) {
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      _setForegroundLifecycle(false);
      await _syncIntentAndPlayback(
        resetEpoch: resetEpoch,
        listenEpoch: listenEpoch,
        assetIdentifier: assetIdentifier,
        displayGeneration: displayGeneration,
        displayGate: displayGate,
        startsNewNavigationActivation: false,
        clearsPendingNavigationActivation: true,
        permission: SystemPlaybackPermission.denied(),
        muted: false,
      );
    });
  }

  /// Foreground resume after lifecycle leave: restore permission and re-apply
  /// preserved intent. Never a navigation activation; never mutates intent.
  Future<void> onForegroundResumeSync({
    required String assetIdentifier,
    required int displayGeneration,
    required FeedMediaRequestGate displayGate,
    required SystemPlaybackPermission permission,
    required bool muted,
  }) {
    // Synchronous so callers building permission after this see foreground=true.
    _setForegroundLifecycle(true);
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      await _syncIntentAndPlayback(
        resetEpoch: resetEpoch,
        listenEpoch: listenEpoch,
        assetIdentifier: assetIdentifier,
        displayGeneration: displayGeneration,
        displayGate: displayGate,
        startsNewNavigationActivation: false,
        clearsPendingNavigationActivation: false,
        permission: permission,
        muted: muted,
      );
    });
  }

  /// Cap 18.4: media-area tap toggles user intent (never a navigation
  /// activation; never clears pending navigation activation).
  Future<void> onUserTapTogglePlay({
    required String assetIdentifier,
    required int displayGeneration,
    required FeedMediaRequestGate displayGate,
    required SystemPlaybackPermission permission,
    required bool muted,
  }) {
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      if (_mayDrivePlayback(resetEpoch, listenEpoch)) {
        _setUserIntentWantsPlay(!_userIntentWantsPlay);
      }
      await _syncIntentAndPlayback(
        resetEpoch: resetEpoch,
        listenEpoch: listenEpoch,
        assetIdentifier: assetIdentifier,
        displayGeneration: displayGeneration,
        displayGate: displayGate,
        startsNewNavigationActivation: false,
        clearsPendingNavigationActivation: false,
        permission: permission,
        muted: muted,
      );
    });
  }

  /// Cap 18.5 scrub release — await seek with wall-clock cap so [_enqueue]
  /// cannot deadlock when Host zero-tolerance seek never callbacks.
  static const Duration _scrubSeekTimeout = Duration(milliseconds: 900);

  Future<bool> _attemptScrubSeek(double positionSeconds) async {
    try {
      await _playback.seek(positionSeconds).timeout(_scrubSeekTimeout);
      return true;
    } on TimeoutException {
      debugPrint(
        'WT18.5.scrubPreview seekDiag dartTimeout '
        'requestSec=${positionSeconds.toStringAsFixed(2)}',
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Cap 18.5: single seek on release, then restore effective play/pause.
  /// Cap 19.2b: no mechanical pause on drag begin — main picture follows
  /// [effectiveShouldPlay] while dragging.
  Future<void> onUserScrubComplete({
    required String assetIdentifier,
    required int displayGeneration,
    required FeedMediaRequestGate displayGate,
    required double positionSeconds,
    required SystemPlaybackPermission permission,
    required bool muted,
  }) {
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      final capturedGen = displayGeneration;

      bool stillCurrent() =>
          _mayDrivePlayback(resetEpoch, listenEpoch) &&
          _gateStillCurrent(displayGate, capturedGen);

      // A list reset already paused outside this queue, so an outdated scrub
      // only has to stop here, including after its seek returns.
      if (!stillCurrent()) {
        return;
      }

      // Drop stale one-shot nav activation before play — otherwise Host
      // play() consumes pending and seekZeroAndPlay overwrites scrub seek.
      await _playback.setPlaybackIntent(
        PlaybackIntent(
          assetIdentifier: assetIdentifier,
          wantsPlay: _userIntentWantsPlay,
          startsNewNavigationActivation: false,
          clearsPendingNavigationActivation: true,
        ),
      );
      if (!stillCurrent()) {
        return;
      }

      var seekApplied = await _attemptScrubSeek(positionSeconds);
      if (!seekApplied) {
        seekApplied = await _attemptScrubSeek(positionSeconds);
      }
      if (!stillCurrent()) {
        return;
      }
      if (!seekApplied) {
        // Best-effort resume from current playhead when Host rejected both seeks.
      }

      _markIntentSynced(
        assetIdentifier: assetIdentifier,
        displayGeneration: capturedGen,
      );

      final effective = effectiveShouldPlay(
        userIntentWantsPlay: _userIntentWantsPlay,
        permission: permission,
      );

      if (effective) {
        await _playback.setMute(muted);
        if (!stillCurrent()) {
          return;
        }
        await _playback.playFromCurrentPosition();
      } else {
        await _playback.pause();
      }
    });
  }

  /// Swipe-away / source switch: mechanical pause without intent mutation.
  Future<void> onLeaveCurrent() {
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      if (!_mayEmitPauseWhenBlocked(listenEpoch)) {
        return;
      }
      await _playback.pause();
    });
  }

  /// Cap 21.4b: full-screen Browse cover (Build a Pool) opened.
  ///
  /// Sets user intent to paused + Host pause so the center play affordance is
  /// already painted under the cover and visible the instant the route pops
  /// (no empty frame, no double-tap). Distinct from [onLeaveForeground]
  /// (preserves intent for auto-resume) and [onLeaveCurrent] (mechanical).
  /// Pair with [onVideoBecomeCurrent] `browseCoverOpen: true` so a later
  /// L1→L2 become-current under the cover cannot re-arm nav activation.
  /// Cap 40: while Listen-held, Create still marks pause intent; no Host pause.
  Future<void> onBrowseCoverOpened() {
    if (hasPendingListResetLanding) {
      // Opened after a list reset committed, before its landing activated.
      _listResetLandingPaused = true;
      _setUserIntentWantsPlay(false);
    }
    if (_listenHeld) {
      _setUserIntentWantsPlay(false);
    }
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      if (_mayDrivePlayback(resetEpoch, listenEpoch)) {
        _setUserIntentWantsPlay(false);
      }
      if (!_mayEmitPauseWhenBlocked(listenEpoch)) {
        return;
      }
      await _playback.pause();
    });
  }

  Future<void> _onSystemStop(String assetIdentifier) {
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      if (_disposed ||
          !_mayDrivePlayback(resetEpoch, listenEpoch) ||
          assetIdentifier != _lastIntentSyncAssetId) {
        return;
      }
      _setUserIntentWantsPlay(false);
      await _playback.pause();
    });
  }

  /// PvTransitionGuard handoff resume — preserves user intent, no nav activation.
  Future<void> onTransitionHandoffResume({
    required String assetIdentifier,
    required bool Function() isStillCurrentPage,
    required SystemPlaybackPermission permission,
    required bool muted,
  }) {
    final resetEpoch = _listResetEpoch;
    final listenEpoch = _listenEpoch;
    return _enqueue(() async {
      if (!isStillCurrentPage()) {
        return;
      }
      await _syncIntentAndPlayback(
        resetEpoch: resetEpoch,
        listenEpoch: listenEpoch,
        assetIdentifier: assetIdentifier,
        displayGeneration: _lastIntentSyncDisplayGeneration ?? -1,
        displayGate: null,
        startsNewNavigationActivation: false,
        clearsPendingNavigationActivation: false,
        permission: permission,
        muted: muted,
        staleGuard: isStillCurrentPage,
      );
    });
  }

  Future<void> _syncIntentAndPlayback({
    required int resetEpoch,
    required int listenEpoch,
    required String assetIdentifier,
    required int displayGeneration,
    required FeedMediaRequestGate? displayGate,
    required bool startsNewNavigationActivation,
    required bool clearsPendingNavigationActivation,
    required SystemPlaybackPermission permission,
    required bool muted,
    bool Function()? staleGuard,
    double? resumePlayheadSeconds,
  }) async {
    if (!_mayDrivePlayback(resetEpoch, listenEpoch)) {
      if (_mayEmitPauseWhenBlocked(listenEpoch)) {
        await _playback.pause();
      }
      return;
    }
    final capturedGen = displayGeneration;

    // A list reset pauses outside this queue when it begins, so an operation
    // it interrupts only has to stop.
    bool stillCurrent() {
      if (!_mayDrivePlayback(resetEpoch, listenEpoch)) {
        return false;
      }
      if (staleGuard != null && !staleGuard()) {
        return false;
      }
      return _gateStillCurrent(displayGate, capturedGen);
    }

    if (!stillCurrent()) {
      return;
    }

    final wantsPlay = _userIntentWantsPlay;
    await _playback.setPlaybackIntent(
      PlaybackIntent(
        assetIdentifier: assetIdentifier,
        wantsPlay: wantsPlay,
        startsNewNavigationActivation: startsNewNavigationActivation,
        clearsPendingNavigationActivation: clearsPendingNavigationActivation,
      ),
    );

    if (!stillCurrent()) {
      return;
    }

    _markIntentSynced(
      assetIdentifier: assetIdentifier,
      displayGeneration: capturedGen,
    );

    // Cap 28.4: after player re-prepare (seek0 default), restore leave playhead
    // before play/pause. Prefer playFromCurrentPosition after seek so Host
    // re-enter seek-zero policy is not re-armed.
    final resumeSec = resumePlayheadSeconds;
    if (resumeSec != null && resumeSec.isFinite && resumeSec > 0) {
      await _attemptScrubSeek(resumeSec);
      if (!stillCurrent()) {
        return;
      }
    }

    final effective = effectiveShouldPlay(
      userIntentWantsPlay: _userIntentWantsPlay,
      permission: permission,
    );

    if (effective) {
      await _playback.setMute(muted);
      if (!stillCurrent()) {
        return;
      }
      if (resumeSec != null && resumeSec.isFinite && resumeSec > 0) {
        await _playback.playFromCurrentPosition();
      } else {
        await _playback.play();
      }
    } else {
      await _playback.pause();
    }

    if (!stillCurrent()) {
      return;
    }
  }
}
