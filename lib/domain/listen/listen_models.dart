import 'package:waketok/domain/session/order_policy.dart';

enum ListenPhase {
  inactive,

  /// Session is on and waiting for the first-round list (after [ListenRepository.arm]).
  awaitingPlan,

  /// The target is not in the player yet. The previous item may still sound.
  loading,
  playing,

  /// Playback is wanted but no sound has started yet.
  buffering,
  paused,

  /// The target cannot be played. See [ListenState.blockReason].
  blocked,
}

enum ListenBlockReason { notOnDevice, noAudio, assetMissing, playbackFailed }

enum ListenEnterFailure { invalidPlan, audioSession }

/// How [ListenRepository.exit] finishes Listen mode (Cap 40).
enum ListenExitMode {
  /// Keep playing and hand the queue player to Browse.
  continueAndHandoff,

  /// Pause inside Swift, then hand off. Returned wantsPlay is from before pause.
  pauseAndHandoff,

  /// Drop the Listen player. Do not hand off.
  discard,
}

/// Listen mode did not start. A session that was already active goes on.
class ListenEnterException implements Exception {
  const ListenEnterException(this.failure);

  final ListenEnterFailure failure;

  @override
  String toString() => 'ListenEnterException(${failure.name})';
}

class ListenPlan {
  const ListenPlan({
    required this.orderedAssetIds,
    required this.order,
    required this.repeatOne,
    required this.fallbackTitle,
  });

  /// Actual order of the first round. Not empty, no repeated ids.
  final List<String> orderedAssetIds;

  /// How later rounds are ordered.
  final OrderPolicy order;
  final bool repeatOne;

  /// Lock Screen title for a video without a file name.
  final String fallbackTitle;
}

class ListenState {
  const ListenState({
    required this.sessionId,
    required this.revision,
    required this.phase,
    required this.round,
    required this.position,
    required this.playToken,
    required this.positionSeconds,
    required this.durationSeconds,
    required this.repeatOne,
    required this.wantsPlay,
    this.blockReason,
    this.assetId,
  });

  static const inactive = ListenState(
    sessionId: 0,
    revision: 0,
    phase: ListenPhase.inactive,
    round: 0,
    position: 0,
    playToken: 0,
    positionSeconds: 0,
    durationSeconds: 0,
    repeatOne: false,
    wantsPlay: false,
  );

  final int sessionId;
  final int revision;
  final ListenPhase phase;
  final ListenBlockReason? blockReason;
  final int round;

  /// Index in the current round. While loading, this is the target.
  final int position;

  /// Identifies one play of one item. Pass it to [ListenRepository.seek].
  final int playToken;

  /// Null when inactive.
  final String? assetId;
  final double positionSeconds;
  final double durationSeconds;
  final bool repeatOne;
  final bool wantsPlay;

  bool get isActive => phase != ListenPhase.inactive;
}

/// Result of [ListenRepository.exit].
class ListenExitResult {
  const ListenExitResult({
    required this.sessionId,
    required this.positionSeconds,
    required this.wantsPlay,
    required this.handedOff,
    this.assetId,
  });

  final int sessionId;
  final String? assetId;
  final double positionSeconds;
  final bool wantsPlay;
  final bool handedOff;
}
