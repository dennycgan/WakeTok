import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/listen_repository_provider.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/listen/listen_repository.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/playback_coordinator_provider.dart';

/// Cap 40.3: Listen enter / reset / exit orchestration (no UI entry yet).
enum BrowseListenPhase {
  off,
  arming,
  awaitingPlan,
  on,
  exiting,
}

@immutable
class BrowseListenSessionState {
  const BrowseListenSessionState({
    this.phase = BrowseListenPhase.off,
    this.ownedSessionId,
    this.repeatOne = false,
    this.coveringMedia = false,
    this.lastFailure,
  });

  final BrowseListenPhase phase;
  final int? ownedSessionId;
  final bool repeatOne;
  final bool coveringMedia;
  final BrowseListenFailure? lastFailure;

  BrowseListenSessionState copyWith({
    BrowseListenPhase? phase,
    int? ownedSessionId,
    bool clearOwnedSessionId = false,
    bool? repeatOne,
    bool? coveringMedia,
    BrowseListenFailure? lastFailure,
    bool clearLastFailure = false,
  }) {
    return BrowseListenSessionState(
      phase: phase ?? this.phase,
      ownedSessionId: clearOwnedSessionId
          ? null
          : (ownedSessionId ?? this.ownedSessionId),
      repeatOne: repeatOne ?? this.repeatOne,
      coveringMedia: coveringMedia ?? this.coveringMedia,
      lastFailure: clearLastFailure
          ? null
          : (lastFailure ?? this.lastFailure),
    );
  }
}

enum BrowseListenFailureKind { arm, enterRead, noVideos, enterFailed }

@immutable
class BrowseListenFailure {
  const BrowseListenFailure(this.kind, [this.detail]);

  final BrowseListenFailureKind kind;
  final Object? detail;
}

/// Result of [BrowseListenSessionNotifier.enter] / [retryEnter].
enum BrowseListenEnterResult {
  entered,
  armFailed,
  readFailed,
  noVideos,
  emptyPool,
  enterFailed,
  cancelled,
  unsupported,
  superseded,
}

/// Result of [BrowseListenSessionNotifier.exit] / [leaveBrowse].
enum BrowseListenExitResultKind {
  exited,
  ignored,
  unsupported,
}

final browseListenSessionProvider =
    NotifierProvider<BrowseListenSessionNotifier, BrowseListenSessionState>(
      BrowseListenSessionNotifier.new,
    );

/// Cap 40.4a: Action Column / left-swipe disable while Listen phase ≠ off.
final browseListenChromeDisabledProvider = Provider<bool>((ref) {
  if (!ref.watch(platformCapabilitiesProvider).supportsListenMode) {
    return false;
  }
  return ref.watch(
    browseListenSessionProvider.select((s) => s.phase != BrowseListenPhase.off),
  );
});

@immutable
class BrowseListenPendingHandoff {
  const BrowseListenPendingHandoff({
    required this.roundEpoch,
    required this.assetId,
  });

  final int roundEpoch;
  final String assetId;
}

class BrowseListenSessionNotifier extends Notifier<BrowseListenSessionState> {
  int _opGen = 0;
  BrowseListenResetControl? _inFlightResetControl;
  Future<BrowseListenEnterResult>? _inFlightEnter;

  /// Arming-only: media tap before arm returns → pauseListen after arm.
  bool _pendingPauseAfterArm = false;

  /// Cap 40.4a §3.5: restore-exit mark for Feed (cleared without notify).
  int? _pendingHandoffRoundEpoch;
  String? _pendingHandoffAssetId;

  /// Cap 40.4a: bumps when arm fails so Feed can sync the current video page.
  int _armFailureResumeEpoch = 0;

  ListenRepository get _listen => ref.read(listenRepositoryProvider);

  bool get _supportsListen =>
      ref.read(platformCapabilitiesProvider).supportsListenMode;

  int? get pendingHandoffRoundEpoch => _pendingHandoffRoundEpoch;

  String? get pendingHandoffAssetId => _pendingHandoffAssetId;

  int get armFailureResumeEpoch => _armFailureResumeEpoch;

  @override
  BrowseListenSessionState build() => const BrowseListenSessionState();

  /// Feed build (browseActive): consume once when epoch+id match; else clear.
  /// Safe during build — does not notify listeners.
  BrowseListenPendingHandoff? consumePendingHandoff({
    required int roundEpoch,
    required String currentAssetId,
  }) {
    final epoch = _pendingHandoffRoundEpoch;
    final id = _pendingHandoffAssetId;
    if (epoch == null || id == null) {
      return null;
    }
    if (epoch != roundEpoch || id != currentAssetId) {
      _pendingHandoffRoundEpoch = null;
      _pendingHandoffAssetId = null;
      return null;
    }
    _pendingHandoffRoundEpoch = null;
    _pendingHandoffAssetId = null;
    return BrowseListenPendingHandoff(roundEpoch: epoch, assetId: id);
  }

  void clearPendingHandoff() {
    _pendingHandoffRoundEpoch = null;
    _pendingHandoffAssetId = null;
  }

  void _notePendingHandoff({
    required int roundEpoch,
    required String? assetId,
  }) {
    if (assetId == null || assetId.isEmpty) {
      clearPendingHandoff();
      return;
    }
    _pendingHandoffRoundEpoch = roundEpoch;
    _pendingHandoffAssetId = assetId;
  }

  /// Cap 40 §8.1 / §8.2: always arm → reset → enterListen.
  Future<BrowseListenEnterResult> enter({
    required bool repeatOne,
    required OrderPolicy order,
    required String fallbackTitle,
  }) {
    return _inFlightEnter ??= _enter(
      repeatOne: repeatOne,
      order: order,
      fallbackTitle: fallbackTitle,
    ).whenComplete(() => _inFlightEnter = null);
  }

  /// Cap 40 §8.4 Retry: same path as [enter].
  Future<BrowseListenEnterResult> retryEnter({
    required bool repeatOne,
    required OrderPolicy order,
    required String fallbackTitle,
  }) {
    return enter(
      repeatOne: repeatOne,
      order: order,
      fallbackTitle: fallbackTitle,
    );
  }

  /// Cap 40.4b: update Swift + [state.repeatOne]. False / throw → unchanged.
  Future<bool> setRepeatOne(bool repeatOne) async {
    if (!_supportsListen) {
      return false;
    }
    final id = state.ownedSessionId;
    if (id == null || state.phase == BrowseListenPhase.off) {
      return false;
    }
    try {
      final ok = await _listen.setRepeatOne(id, repeatOne);
      if (!ok) {
        return false;
      }
      if (state.ownedSessionId != id) {
        return false;
      }
      state = state.copyWith(repeatOne: repeatOne);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// True while arming or a Listen-enter list read is in flight (exit disabled).
  bool get isArmingOrReading {
    final phase = state.phase;
    if (phase == BrowseListenPhase.arming) {
      return true;
    }
    return phase == BrowseListenPhase.awaitingPlan &&
        _inFlightResetControl != null;
  }

  /// Cap 40 §8.1: pause latch during arming / awaitingPlan only.
  void notePauseTap() {
    final phase = state.phase;
    if (phase == BrowseListenPhase.arming) {
      _pendingPauseAfterArm = true;
      return;
    }
    if (phase == BrowseListenPhase.awaitingPlan) {
      final id = state.ownedSessionId;
      if (id != null) {
        unawaited(_listen.pause(id));
      }
    }
  }

  Future<BrowseListenEnterResult> _enter({
    required bool repeatOne,
    required OrderPolicy order,
    required String fallbackTitle,
  }) async {
    if (!_supportsListen) {
      return BrowseListenEnterResult.unsupported;
    }

    final phaseBefore = state.phase;
    final wasListenOn =
        phaseBefore == BrowseListenPhase.on ||
        (phaseBefore == BrowseListenPhase.awaitingPlan &&
            state.ownedSessionId != null);

    // §8.1 step 1 — sync: pause + Listen lock + cover + op gen.
    final op = ++_opGen;
    _pendingPauseAfterArm = false;
    clearPendingHandoff();
    final coordinator = ref.read(playbackCoordinatorProvider);
    coordinator.beginListenHold();
    state = state.copyWith(
      phase: BrowseListenPhase.arming,
      repeatOne: repeatOne,
      coveringMedia: true,
      clearLastFailure: true,
    );

    late final int sessionId;
    try {
      final armed = await _listen.arm(fallbackTitle);
      if (!_stillCurrent(op)) {
        // Superseding party owns lock + phase; only discard this arm.
        unawaited(_listen.exit(armed.sessionId, ListenExitMode.discard));
        return BrowseListenEnterResult.cancelled;
      }
      sessionId = armed.sessionId;
      state = state.copyWith(
        phase: BrowseListenPhase.awaitingPlan,
        ownedSessionId: sessionId,
      );
      if (_pendingPauseAfterArm) {
        _pendingPauseAfterArm = false;
        unawaited(_listen.pause(sessionId));
      }
    } catch (error) {
      if (!_stillCurrent(op)) {
        return BrowseListenEnterResult.cancelled;
      }
      // Arm failure: this op still owns the lock. Feed bumps
      // foregroundResumeSyncEpoch when it sees [armFailureResumeEpoch].
      coordinator.releaseListenHold();
      _armFailureResumeEpoch += 1;
      state = state.copyWith(
        phase: BrowseListenPhase.off,
        clearOwnedSessionId: true,
        coveringMedia: false,
        lastFailure: BrowseListenFailure(
          BrowseListenFailureKind.arm,
          error is ListenEnterException ? error.failure : error,
        ),
      );
      return BrowseListenEnterResult.armFailed;
    }

    if (!_stillCurrent(op)) {
      unawaited(_listen.exit(sessionId, ListenExitMode.discard));
      return BrowseListenEnterResult.cancelled;
    }

    // §8.1 step 3 sync after arm: write order if it changes the effective one.
    final preference = ref.read(browseOrderPreferenceProvider);
    final effective = preference ?? OrderPolicy.shuffle;
    if (order != effective) {
      ref.read(browseOrderPreferenceProvider.notifier).setPreference(order);
    }

    final control = BrowseListenResetControl();
    _inFlightResetControl = control;
    Future<ListenState>? enterFuture;

    final resetOutcome = await ref.read(browseListResetProvider.notifier).start(
      listen: BrowseListenResetRequest(
        repeatOne: repeatOne,
        control: control,
        onPauseTap: notePauseTap,
      ),
      onListenCommit: (screenIds) {
        final id = state.ownedSessionId;
        if (id == null || screenIds.isEmpty) {
          return;
        }
        final planOrder =
            ref.read(browseOrderPreferenceProvider) ?? OrderPolicy.shuffle;
        final pending = _listen.enter(
          ListenPlan(
            orderedAssetIds: screenIds,
            order: planOrder,
            repeatOne: repeatOne,
            fallbackTitle: fallbackTitle,
          ),
        );
        // Swallow unhandled errors if a superseding path never awaits.
        pending.ignore();
        enterFuture = pending;
      },
      onListenDiscardAtCommit: () {
        _discardOwnedSync(sessionId: state.ownedSessionId);
        coordinator.releaseListenHold();
        state = state.copyWith(
          clearOwnedSessionId: true,
          coveringMedia: false,
        );
      },
    );
    _inFlightResetControl = null;

    if (!_stillCurrent(op)) {
      unawaited(_listen.exit(sessionId, ListenExitMode.discard));
      enterFuture?.ignore();
      return BrowseListenEnterResult.cancelled;
    }

    switch (resetOutcome) {
      case BrowseListResetOutcome.superseded:
        unawaited(_listen.exit(sessionId, ListenExitMode.discard));
        enterFuture?.ignore();
        if (coordinator.isListenHeld) {
          coordinator.releaseListenHold();
        }
        _setOff();
        return BrowseListenEnterResult.superseded;
      case BrowseListResetOutcome.failed:
        if (wasListenOn) {
          state = state.copyWith(
            phase: BrowseListenPhase.awaitingPlan,
            ownedSessionId: sessionId,
            coveringMedia: false,
            lastFailure: const BrowseListenFailure(
              BrowseListenFailureKind.enterRead,
            ),
          );
          return BrowseListenEnterResult.readFailed;
        }
        unawaited(_listen.exit(sessionId, ListenExitMode.discard));
        if (coordinator.isListenHeld) {
          coordinator.releaseListenHold();
        }
        state = state.copyWith(
          phase: BrowseListenPhase.off,
          clearOwnedSessionId: true,
          coveringMedia: false,
          lastFailure: const BrowseListenFailure(
            BrowseListenFailureKind.enterRead,
          ),
        );
        return BrowseListenEnterResult.readFailed;
      case BrowseListResetOutcome.completedNoVideos:
        state = state.copyWith(
          phase: BrowseListenPhase.off,
          clearOwnedSessionId: true,
          coveringMedia: false,
          lastFailure: const BrowseListenFailure(
            BrowseListenFailureKind.noVideos,
          ),
        );
        return BrowseListenEnterResult.noVideos;
      case BrowseListResetOutcome.completed:
        final ids = ref
                .read(browseSessionProvider)
                .asData
                ?.value
                .orderedAssetIds ??
            const <String>[];
        if (ids.isEmpty) {
          state = state.copyWith(
            phase: BrowseListenPhase.off,
            clearOwnedSessionId: true,
            coveringMedia: false,
          );
          return BrowseListenEnterResult.emptyPool;
        }
        final pending = enterFuture;
        if (pending == null) {
          unawaited(_listen.exit(sessionId, ListenExitMode.discard));
          if (coordinator.isListenHeld) {
            coordinator.releaseListenHold();
          }
          _setOff();
          return BrowseListenEnterResult.enterFailed;
        }
        try {
          final entered = await pending;
          if (!_stillCurrent(op)) {
            unawaited(_listen.exit(entered.sessionId, ListenExitMode.discard));
            return BrowseListenEnterResult.cancelled;
          }
          if (entered.sessionId != sessionId) {
            _handleEnterFailedSync(op: op, sessionId: sessionId);
            return BrowseListenEnterResult.enterFailed;
          }
          state = state.copyWith(
            phase: BrowseListenPhase.on,
            ownedSessionId: entered.sessionId,
            coveringMedia: false,
            clearLastFailure: true,
          );
          return BrowseListenEnterResult.entered;
        } catch (error) {
          if (!_stillCurrent(op)) {
            return BrowseListenEnterResult.cancelled;
          }
          _handleEnterFailedSync(op: op, sessionId: sessionId, detail: error);
          return BrowseListenEnterResult.enterFailed;
        }
    }
  }

  /// Cap 40 §8.1: enterListen threw — sync discard, release, restore at 0.
  void _handleEnterFailedSync({
    required int op,
    required int sessionId,
    Object? detail,
  }) {
    if (!_stillCurrent(op)) {
      return;
    }
    final coordinator = ref.read(playbackCoordinatorProvider);
    _discardOwnedSync(sessionId: sessionId);
    coordinator.releaseListenHold();
    final session = ref.read(browseSessionProvider.notifier);
    if (session.listenBypass != null) {
      session.restoreFullPoolFromBypass(landingAssetId: null);
    }
    ref.read(mainBrowseFeedIndexProvider.notifier).setIndex(0);
    state = state.copyWith(
      phase: BrowseListenPhase.off,
      clearOwnedSessionId: true,
      coveringMedia: false,
      lastFailure: BrowseListenFailure(
        BrowseListenFailureKind.enterFailed,
        detail ?? enterErrorPlaceholder,
      ),
    );
  }

  static const enterErrorPlaceholder = 'enterListen failed';

  /// Cap 40 §8.3: exit when [on], or awaitingPlan with no in-flight reset.
  /// Arming / reading leave only via [leaveBrowse]. Lock stays held after a
  /// restore exit — Feed releases it post-frame (§3.5).
  Future<BrowseListenExitResultKind> exit({
    required ListenExitMode mode,
    bool forcePauseIntent = false,
  }) async {
    if (!_supportsListen) {
      return BrowseListenExitResultKind.unsupported;
    }
    if (state.phase == BrowseListenPhase.exiting) {
      return BrowseListenExitResultKind.ignored;
    }
    final phase = state.phase;
    final reading = phase == BrowseListenPhase.awaitingPlan &&
        _inFlightResetControl != null;
    final allowed = phase == BrowseListenPhase.on ||
        (phase == BrowseListenPhase.awaitingPlan && !reading);
    if (!allowed) {
      return BrowseListenExitResultKind.ignored;
    }
    final owned = state.ownedSessionId;
    if (owned == null) {
      return BrowseListenExitResultKind.ignored;
    }

    final op = ++_opGen;
    state = state.copyWith(phase: BrowseListenPhase.exiting);

    final result = await _listen.exit(owned, mode);
    if (!_stillCurrent(op)) {
      return BrowseListenExitResultKind.exited;
    }

    final coordinator = ref.read(playbackCoordinatorProvider);
    coordinator.setListenExitIntent(
      wantsPlay: forcePauseIntent ? false : result.wantsPlay,
    );

    if (mode == ListenExitMode.discard) {
      clearPendingHandoff();
      ref.read(browseSessionProvider.notifier).clearListenBypass();
      coordinator.releaseListenHold();
      _setOff();
      return BrowseListenExitResultKind.exited;
    }

    final session = ref.read(browseSessionProvider.notifier);
    if (session.listenBypass != null) {
      final landing = session.restoreFullPoolFromBypass(
        landingAssetId: result.assetId,
      );
      ref.read(mainBrowseFeedIndexProvider.notifier).setIndex(landing);
      final view = ref.read(browseSessionProvider).asData?.value;
      if (view != null && view.orderedAssetIds.isNotEmpty) {
        final safe = landing.clamp(0, view.orderedAssetIds.length - 1);
        _notePendingHandoff(
          roundEpoch: view.roundEpoch,
          assetId: view.orderedAssetIds[safe],
        );
      } else {
        clearPendingHandoff();
      }
    } else {
      clearPendingHandoff();
    }

    state = state.copyWith(
      phase: BrowseListenPhase.off,
      clearOwnedSessionId: true,
      coveringMedia: false,
    );
    // Listen hold stays until Feed post-frame releaseListenHold (40.4).
    return BrowseListenExitResultKind.exited;
  }

  /// Cap 40: single Settings / Create entry.
  Future<BrowseListenExitResultKind> leaveBrowse({
    required bool pauseIntent,
  }) async {
    if (!_supportsListen) {
      return BrowseListenExitResultKind.unsupported;
    }
    final phase = state.phase;
    final coordinator = ref.read(playbackCoordinatorProvider);

    if (phase == BrowseListenPhase.arming) {
      _opGen++;
      final owned = state.ownedSessionId;
      if (owned != null) {
        unawaited(_listen.exit(owned, ListenExitMode.discard));
      }
      if (pauseIntent) {
        coordinator.setListenExitIntent(wantsPlay: false);
      }
      // Mid-Listen reset arming: restore bypass to the on-screen item.
      // First enter has no bypass — list unchanged.
      final session = ref.read(browseSessionProvider.notifier);
      if (session.listenBypass != null) {
        final landingId = _currentScreenAssetId();
        final landing = session.restoreFullPoolFromBypass(
          landingAssetId: landingId,
        );
        ref.read(mainBrowseFeedIndexProvider.notifier).setIndex(landing);
      }
      coordinator.releaseListenHold();
      _setOff();
      return BrowseListenExitResultKind.exited;
    }

    if (phase == BrowseListenPhase.awaitingPlan &&
        _inFlightResetControl != null) {
      _opGen++;
      _inFlightResetControl!.convertToNormalReset = true;
      final owned = state.ownedSessionId;
      if (owned != null) {
        unawaited(_listen.exit(owned, ListenExitMode.discard));
      }
      if (pauseIntent) {
        coordinator.setListenExitIntent(wantsPlay: false);
        ref.read(browseListResetProvider.notifier).notePauseTap();
      }
      coordinator.releaseListenHold();
      state = state.copyWith(
        phase: BrowseListenPhase.off,
        clearOwnedSessionId: true,
        coveringMedia: false,
      );
      return BrowseListenExitResultKind.exited;
    }

    if (phase == BrowseListenPhase.on ||
        phase == BrowseListenPhase.awaitingPlan) {
      return exit(
        mode: ListenExitMode.pauseAndHandoff,
        forcePauseIntent: pauseIntent,
      );
    }

    return BrowseListenExitResultKind.ignored;
  }

  /// Cap 40 §8.3: called at the start of [BrowseSessionNotifier.restartSession]
  /// (source switch and access-scope restart). Issues discard before any await.
  ///
  /// After a restore exit the Listen hold can remain while [phase] is already
  /// off — that path must still release. Session-only tests that never mount
  /// playback must not hit [playbackCoordinatorProvider] here.
  void discardListenForSessionRestart() {
    final listenIdle = state.ownedSessionId == null &&
        state.phase == BrowseListenPhase.off &&
        _inFlightResetControl == null &&
        _pendingHandoffRoundEpoch == null;
    final held = ref.exists(playbackCoordinatorProvider) &&
        ref.read(playbackCoordinatorProvider).isListenHeld;
    if (listenIdle && !held) {
      return;
    }
    _opGen++;
    clearPendingHandoff();
    final owned = state.ownedSessionId;
    if (owned != null) {
      unawaited(_listen.exit(owned, ListenExitMode.discard));
    }
    ref.read(browseSessionProvider.notifier).clearListenBypass();
    if (ref.exists(playbackCoordinatorProvider)) {
      final coordinator = ref.read(playbackCoordinatorProvider);
      if (coordinator.isListenHeld) {
        coordinator.releaseListenHold();
      }
    }
    if (state.phase != BrowseListenPhase.off || state.ownedSessionId != null) {
      state = state.copyWith(
        phase: BrowseListenPhase.off,
        clearOwnedSessionId: true,
        coveringMedia: false,
      );
    }
  }

  /// Cap 40 §6: adopt Swift's new round order (40.4 Feed calls this).
  void adoptSwiftRoundOrder({
    required List<String> orderedAssetIds,
    required int landingIndex,
  }) {
    ref.read(browseSessionProvider.notifier).adoptListenRoundOrder(
      orderedAssetIds: orderedAssetIds,
      landingIndex: landingIndex,
    );
    ref.read(mainBrowseFeedIndexProvider.notifier).setIndex(landingIndex);
  }

  /// On-screen asset under the current feed index, or null on failure / empty.
  String? _currentScreenAssetId() {
    final view = ref.read(browseSessionProvider).asData?.value;
    if (view == null) {
      return null;
    }
    final ids = view.orderedAssetIds;
    if (ids.isEmpty) {
      return null;
    }
    final index = ref.read(mainBrowseFeedIndexProvider);
    if (index < 0 || index >= ids.length) {
      return ids.first;
    }
    return ids[index];
  }

  bool _stillCurrent(int op) => ref.mounted && op == _opGen;

  void _setOff() {
    state = state.copyWith(
      phase: BrowseListenPhase.off,
      clearOwnedSessionId: true,
      coveringMedia: false,
    );
  }

  void _discardOwnedSync({int? sessionId}) {
    final id = sessionId ?? state.ownedSessionId;
    if (id == null) {
      return;
    }
    unawaited(_listen.exit(id, ListenExitMode.discard));
    state = state.copyWith(clearOwnedSessionId: true);
  }
}
