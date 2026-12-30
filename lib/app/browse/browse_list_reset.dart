import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/playback_coordinator_provider.dart';

export 'package:waketok/app/browse/browse_session_providers.dart'
    show
        BrowseListResetFailure,
        BrowseListResetOutcome,
        BrowseListenResetControl,
        BrowseListenResetRequest;

/// How long the old picture stays before the waiting state (Cap 38).
const Duration kBrowseListResetWaitDelay = Duration(milliseconds: 300);

/// Where a reset lands in the new list.
sealed class BrowseListLanding {
  const BrowseListLanding();
}

/// Land on the first item.
final class BrowseListLandingFirst extends BrowseListLanding {
  const BrowseListLandingFirst();
}

@immutable
class BrowseListResetState {
  const BrowseListResetState({
    this.active = false,
    this.showWait = false,
    this.pausedByUser = false,
  });

  /// From the tap until the new list is published, or the reset fails or is
  /// superseded.
  final bool active;

  /// The old picture gives way to the waiting state.
  final bool showWait;

  /// The user paused during the reset; the landing item must not autoplay.
  final bool pausedByUser;

  BrowseListResetState copyWith({bool? showWait, bool? pausedByUser}) {
    return BrowseListResetState(
      active: active,
      showWait: showWait ?? this.showWait,
      pausedByUser: pausedByUser ?? this.pausedByUser,
    );
  }
}

/// Cap 38: the only way to reset the current list. Owns the step order and
/// the waiting-state timer; the Session loads, the playback coordinator holds
/// playback, and the Feed owns the picture and the landing activation.
///
/// Cap 40: optional [listen] reads full pool + Videos, filters the screen
/// list, and invokes [onListenCommit] in the same sync section as publish.
final browseListResetProvider =
    NotifierProvider<BrowseListResetNotifier, BrowseListResetState>(
      BrowseListResetNotifier.new,
    );

class BrowseListResetNotifier extends Notifier<BrowseListResetState> {
  Future<BrowseListResetOutcome>? _inFlight;
  Timer? _waitTimer;
  void Function()? _listenOnPauseTap;

  @override
  BrowseListResetState build() {
    // A full-screen cover counts as a pause, as it does outside a reset.
    ref.listen<bool>(browseCoveringRouteOpenProvider, (previous, open) {
      if (open) {
        notePauseTap();
      }
    });
    ref.onDispose(() => _waitTimer?.cancel());
    return const BrowseListResetState();
  }

  /// Reload the library and rebuild the current list with the applied order.
  ///
  /// Everything up to the library read is synchronous, so the old page cannot
  /// start playback in between. A call during a reset joins the running one.
  Future<BrowseListResetOutcome> start({
    BrowseListLanding landing = const BrowseListLandingFirst(),
    bool showWaitImmediately = false,
    BrowseListenResetRequest? listen,
    void Function(List<String> screenIds)? onListenCommit,
    void Function()? onListenDiscardAtCommit,
  }) {
    return _inFlight ??= _run(
      landing: landing,
      showWaitImmediately: showWaitImmediately,
      listen: listen,
      onListenCommit: onListenCommit,
      onListenDiscardAtCommit: onListenDiscardAtCommit,
    );
  }

  /// A media-area tap during the reset. A second tap does not undo it.
  /// Cap 40: also forwards to [BrowseListenResetRequest.onPauseTap].
  void notePauseTap() {
    if (!state.active) {
      return;
    }
    if (!state.pausedByUser) {
      state = state.copyWith(pausedByUser: true);
    }
    _listenOnPauseTap?.call();
  }

  Future<BrowseListResetOutcome> _run({
    required BrowseListLanding landing,
    required bool showWaitImmediately,
    required BrowseListenResetRequest? listen,
    required void Function(List<String> screenIds)? onListenCommit,
    required void Function()? onListenDiscardAtCommit,
  }) async {
    final coordinator = ref.read(playbackCoordinatorProvider);
    final session = ref.read(browseSessionProvider.notifier);
    var committed = false;
    _listenOnPauseTap = listen?.onPauseTap;

    coordinator.beginListResetHold();
    try {
      // The token change and the load generation change must not be separated:
      // otherwise an older load could write its result into the new cache.
      ref.read(browseSnapshotCacheProvider.notifier).clear();
      final outcome = session.resetCurrentList(
        landingIndex: (ids) => switch (landing) {
          BrowseListLandingFirst() => 0,
        },
        listen: listen,
        onCommit: ({required landingIndex, required landingRoundEpoch}) {
          if (listen != null) {
            final async = ref.read(browseSessionProvider);
            final screenIds = async.asData?.value.orderedAssetIds;
            if (session.listenBypass != null &&
                screenIds != null &&
                screenIds.isNotEmpty) {
              // Videos-only screen list → enterListen in this sync section.
              onListenCommit?.call(screenIds);
            } else if (!async.hasError) {
              // Empty pool or no-videos success → discard + release here.
              // Read failures leave hasError; the controller handles those
              // after await (first enter discards; mid-Listen keeps session).
              onListenDiscardAtCommit?.call();
            }
          }
          _commit(
            landingIndex: landingIndex,
            landingRoundEpoch: landingRoundEpoch,
          );
          committed = true;
        },
      );
      state = const BrowseListResetState(active: true);
      if (showWaitImmediately) {
        _enterWait();
      } else {
        _waitTimer = Timer(kBrowseListResetWaitDelay, _enterWait);
      }
      return await outcome;
    } finally {
      _waitTimer?.cancel();
      _waitTimer = null;
      _listenOnPauseTap = null;
      if (!committed) {
        coordinator.releaseListResetHold();
      }
      if (ref.mounted && state.active) {
        state = const BrowseListResetState();
      }
      _inFlight = null;
    }
  }

  void _enterWait() {
    if (!ref.mounted || !state.active) {
      return;
    }
    state = state.copyWith(showWait: true);
    _clearPlaybackPool();
  }

  /// Same synchronous section as the Session publishing its result.
  void _commit({required int landingIndex, required int? landingRoundEpoch}) {
    ref.read(mainBrowseFeedIndexProvider.notifier).setIndex(landingIndex);
    ref.read(mainBrowseVerticalFeedSettledProvider.notifier).setSettled(true);
    ref
        .read(mainBrowseCurrentAssetHostUnavailableProvider.notifier)
        .setUnavailable(false);
    ref
        .read(mainBrowseCurrentAssetLayer2DisplayReadyProvider.notifier)
        .setReady(false);
    ref
        .read(mainBrowseCurrentLiveMotionMountedProvider.notifier)
        .setMounted(false);
    ref
        .read(mainBrowseCurrentAssetListAvailabilityProvider.notifier)
        .setAvailability(null);
    // Not queued: it must reach the Host before the new list's first load,
    // or the same asset would reuse its old player and position.
    _clearPlaybackPool();
    ref
        .read(playbackCoordinatorProvider)
        .commitListReset(
          landingRoundEpoch: landingRoundEpoch,
          pausedByUser: state.pausedByUser,
        );
    state = const BrowseListResetState();
  }

  void _clearPlaybackPool() {
    unawaited(
      ref.read(playbackRepositoryProvider).clearPlaybackPool().catchError((
        Object error,
      ) {
        debugPrint('list reset clearPlaybackPool failed: $error');
      }),
    );
  }
}
