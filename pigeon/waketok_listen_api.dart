/// Listen mode contract (Cap 39 / ADR-082). iOS only.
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
  });

  /// Increases on every enter, including enter while active.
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

  /// Null when inactive.
  String? assetId;
  double positionSeconds;
  double durationSeconds;
  bool repeatOne;
}

/// Commands return false when [sessionId] is stale or the command cannot run
/// now. The real outcome is the state that follows.
@HostApi()
abstract class ListenApi {
  /// Starts from the first item. While already active, replaces the list
  /// under a new session id without deactivating the audio session.
  ///
  /// Throws `listenInvalidPlan` for an empty list or repeated ids, and
  /// `listenAudioSessionFailed` when activation fails from inactive.
  ListenStateDto enterListen(ListenPlanDto plan);

  /// Does nothing when [sessionId] is stale.
  void exitListen(int sessionId);

  bool playListen(int sessionId);

  bool pauseListen(int sessionId);

  bool nextListen(int sessionId);

  bool previousListen(int sessionId);

  bool setListenRepeatOne(int sessionId, bool repeatOne);

  bool seekListen(int sessionId, int playToken, double seconds);

  ListenStateDto getListenState();

  /// Null when [sessionId] is stale.
  ListenRoundOrderDto? getListenOrder(int sessionId);
}

@FlutterApi()
abstract class ListenFlutterApi {
  void onListenStateChanged(ListenStateDto state);
}
