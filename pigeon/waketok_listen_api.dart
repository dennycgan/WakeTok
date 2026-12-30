/// Listen mode contract (Cap 39–40 / ADR-082 / ADR-083). iOS only.
///
/// Generates Dart and Swift. Do not set `kotlinOut`: Android does not
/// register this channel and must not call it.
///
/// Every type starts with `Listen`, because the Swift output shares one
/// module with `WaketokPlatformApis.g.swift`. That file also supplies
/// `PigeonError`, so this one does not generate an error class.
library;

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/platform/generated/waketok_listen_api.g.dart',
    swiftOut: 'ios/Runner/Platform/Generated/WaketokListenApi.g.swift',
    swiftOptions: SwiftOptions(includeErrorClass: false),
    dartPackageName: 'waketok',
  ),
)

/// How rounds after the first one are ordered.
enum ListenOrderDto { newest, oldest, shuffle }

enum ListenPhaseDto {
  inactive,

  /// Session is active and waiting for the first-round list (after [ListenApi.armListen]).
  awaitingPlan,

  /// The target is not in the player yet. The previous item may still sound.
  loading,
  playing,

  /// Playback is wanted but no sound has started yet.
  buffering,
  paused,

  /// The target cannot be played. See [ListenStateDto.blockReason].
  blocked,
}

enum ListenBlockReasonDto { notOnDevice, noAudio, assetMissing, playbackFailed }

/// How [ListenApi.exitListen] finishes Listen mode (Cap 40).
enum ListenExitModeDto {
  /// Keep playing and hand the queue player to Browse.
  continueAndHandoff,

  /// Pause inside Swift, then hand off. Returned [ListenExitResultDto.wantsPlay]
  /// is the value from before that pause.
  pauseAndHandoff,

  /// Drop the Listen player. Do not hand off.
  discard,
}

class ListenPlanDto {
  ListenPlanDto({
    required this.orderedAssetIds,
    required this.order,
    required this.repeatOne,
    required this.fallbackTitle,
  });

  /// Actual order of the first round. Not empty, no repeated ids.
  List<String> orderedAssetIds;
  ListenOrderDto order;
  bool repeatOne;

  /// Localized Lock Screen title for a video without a file name.
  String fallbackTitle;
}

/// Actual order of one round. Dart adopts it only when both [sessionId] and
/// [round] match the current state.
class ListenRoundOrderDto {
  ListenRoundOrderDto({
    required this.sessionId,
    required this.round,
    required this.orderedAssetIds,
  });

  int sessionId;
  int round;
  List<String> orderedAssetIds;
}

class ListenStateDto {
  ListenStateDto({
    required this.sessionId,
    required this.revision,
    required this.phase,
    this.blockReason,
    required this.round,
    required this.position,
    required this.playToken,
    this.assetId,
    required this.positionSeconds,
    required this.durationSeconds,
    required this.repeatOne,
    required this.wantsPlay,
  });

  /// Increases on every arm, and on enter from inactive / active without arm.
  int sessionId;

  /// Increases on every change. Drop a state older than the one held.
  int revision;
  ListenPhaseDto phase;

  /// Set only when [phase] is [ListenPhaseDto.blocked].
  ListenBlockReasonDto? blockReason;
  int round;

  /// Index in the current round. While loading, this is the target.
  int position;

  /// Identifies one play of one item. Pass it to [ListenApi.seekListen].
  int playToken;

  /// Null when inactive, or while awaiting the first plan with no prior item.
  String? assetId;
  double positionSeconds;
  double durationSeconds;
  bool repeatOne;

  /// Whether playback should resume when an asset becomes ready.
  bool wantsPlay;
}

/// Result of [ListenApi.exitListen].
class ListenExitResultDto {
  ListenExitResultDto({
    required this.sessionId,
    this.assetId,
    required this.positionSeconds,
    required this.wantsPlay,
    required this.handedOff,
  });

  int sessionId;

  /// Landing asset id. Null only when the session id is stale, or when
  /// exiting awaitingPlan on a first enter that never had an item.
  String? assetId;
  double positionSeconds;

  /// For [ListenExitModeDto.pauseAndHandoff], the value from before the pause.
  bool wantsPlay;

  /// True when the same AVQueuePlayer was adopted by Browse.
  bool handedOff;
}

/// Commands return false when [sessionId] is stale or the command cannot run
/// now. The real outcome is the state that follows.
@HostApi()
abstract class ListenApi {
  /// Activates or keeps the playback session, pauses the current item, drops
  /// the prepared item, and refuses old-list seeks. Does not clear the
  /// current item. Always bumps [ListenStateDto.sessionId]. Sets wantsPlay.
  ///
  /// Throws `listenAudioSessionFailed` when activation fails from inactive.
  ListenStateDto armListen(String fallbackTitle);

  /// Starts from the first item at zero seconds (same id still restarts).
  ///
  /// From [ListenPhaseDto.awaitingPlan]: keeps sessionId and wantsPlay.
  /// Without a prior arm: bumps sessionId and sets wantsPlay (Cap 39).
  /// While already active without awaitingPlan: replaces the list under a
  /// new session id without deactivating the audio session.
  ///
  /// Throws `listenInvalidPlan` for an empty list or repeated ids, and
  /// `listenAudioSessionFailed` when activation fails from inactive.
  ListenStateDto enterListen(ListenPlanDto plan);

  ListenExitResultDto exitListen(int sessionId, ListenExitModeDto mode);

  bool playListen(int sessionId);

  bool pauseListen(int sessionId);

  bool nextListen(int sessionId);

  bool previousListen(int sessionId);

  bool setListenRepeatOne(int sessionId, bool repeatOne);

  bool seekListen(int sessionId, int playToken, double seconds);

  /// Plays [assetId] in the current round and sets wantsPlay. Same target
  /// does not restart. Refused while awaitingPlan or when the id is absent.
  bool playListenAsset(int sessionId, String assetId);

  ListenStateDto getListenState();

  /// Null when [sessionId] is stale.
  ListenRoundOrderDto? getListenOrder(int sessionId);
}

@FlutterApi()
abstract class ListenFlutterApi {
  void onListenStateChanged(ListenStateDto state);
}
