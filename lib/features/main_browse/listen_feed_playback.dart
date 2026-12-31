import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/features/main_browse/feed_page_media.dart';

/// Cap 40.4a: how often the scrubber advances between Listen states.
const Duration kListenFeedProgressTick = Duration(milliseconds: 250);

/// True when [state] describes an item of a committed Listen list.
bool listenStateHasTarget(ListenState state) =>
    state.phase != ListenPhase.inactive &&
    state.phase != ListenPhase.awaitingPlan &&
    state.assetId != null;

/// Existing failure chrome for a blocked Listen item.
FeedFailureReason listenFeedFailureReason(ListenBlockReason? reason) {
  return switch (reason) {
    ListenBlockReason.assetMissing => FeedFailureReason.assetUnavailable,
    ListenBlockReason.notOnDevice ||
    ListenBlockReason.noAudio ||
    ListenBlockReason.playbackFailed ||
    null => FeedFailureReason.generic,
  };
}

/// Cap 40.4a §5: latest state of the Listen session the Feed follows, plus
/// the scrubber progress derived from it.
///
/// Swift publishes only when something other than time changes, so the
/// playhead is extrapolated locally while a scrubber listens.
class ListenFeedPlayback extends ChangeNotifier
    implements ValueListenable<ListenState?> {
  ListenFeedPlayback({int Function()? clockMs})
    : _clockMs = clockMs ?? _monotonicClock();

  static int Function() _monotonicClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMilliseconds;
  }

  final int Function() _clockMs;
  ListenState? _state;
  double _anchorSeconds = 0;
  int _anchorMs = 0;
  Timer? _ticker;

  final StreamController<PlaybackRuntimeEvent> _progress =
      StreamController<PlaybackRuntimeEvent>.broadcast();

  /// The scrubber is rebuilt after every swipe, so each listener starts with
  /// the current playhead. One instance: the scrubber rebinds on a new one.
  late final Stream<PlaybackRuntimeEvent> progressEvents =
      Stream<PlaybackRuntimeEvent>.multi((listener) {
        if (_progress.isClosed) {
          listener.close();
          return;
        }
        final now = _event();
        if (now != null) {
          listener.add(now);
        }
        final sub = _progress.stream.listen(
          listener.add,
          onDone: listener.close,
        );
        _syncTicker();
        listener.onCancel = () async {
          await sub.cancel();
          _syncTicker();
        };
      }, isBroadcast: true);

  @override
  ListenState? get value => _state;

  bool get _running => _state?.phase == ListenPhase.playing;

  double get positionSeconds {
    final state = _state;
    if (state == null) {
      return 0;
    }
    var seconds = _anchorSeconds;
    if (_running) {
      seconds += (_clockMs() - _anchorMs) / 1000;
    }
    final duration = state.durationSeconds;
    if (duration > 0 && seconds > duration) {
      return duration;
    }
    return seconds < 0 ? 0 : seconds;
  }

  void update(ListenState? state) {
    _state = state;
    _anchorSeconds = state?.positionSeconds ?? 0;
    _anchorMs = _clockMs();
    _emit();
    _syncTicker();
    notifyListeners();
  }

  /// Move the local playhead until Swift reports the finished seek.
  void noteSeek(double seconds) {
    _anchorSeconds = seconds;
    _anchorMs = _clockMs();
    _emit();
  }

  void _emit() {
    if (_progress.isClosed || !_progress.hasListener) {
      return;
    }
    final event = _event();
    if (event != null) {
      _progress.add(event);
    }
  }

  PlaybackRuntimeEvent? _event() {
    final state = _state;
    final id = state?.assetId;
    if (state == null || id == null) {
      return null;
    }
    return PlaybackRuntimeEvent(
      planId: 'listen-${state.sessionId}',
      currentItemIdentifier: id,
      currentIndex: state.position,
      playbackPositionSeconds: positionSeconds,
      durationSeconds: state.durationSeconds > 0 ? state.durationSeconds : null,
      playbackState: switch (state.phase) {
        ListenPhase.playing => PlaybackRuntimeState.playing,
        ListenPhase.paused => PlaybackRuntimeState.paused,
        ListenPhase.loading => PlaybackRuntimeState.loading,
        ListenPhase.buffering => PlaybackRuntimeState.waitingForMedia,
        ListenPhase.blocked => PlaybackRuntimeState.failed,
        ListenPhase.inactive ||
        ListenPhase.awaitingPlan => PlaybackRuntimeState.idle,
      },
    );
  }

  void _syncTicker() {
    if (_running && !_progress.isClosed && _progress.hasListener) {
      _ticker ??= Timer.periodic(kListenFeedProgressTick, (_) => _emit());
    } else {
      _stopTicker();
    }
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  @override
  void dispose() {
    _stopTicker();
    _state = null;
    unawaited(_progress.close());
    super.dispose();
  }
}
