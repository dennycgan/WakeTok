import 'dart:async';

import 'package:flutter/services.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/listen/listen_repository.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/platform/generated/waketok_listen_api.g.dart' as pigeon;

/// Pigeon [ListenApi] + [ListenFlutterApi] adapter (ADR-082 / Cap 40). iOS only.
class ListenGateway implements ListenRepository, pigeon.ListenFlutterApi {
  ListenGateway({pigeon.ListenApi? api}) : _api = api ?? pigeon.ListenApi() {
    pigeon.ListenFlutterApi.setUp(this);
  }

  final pigeon.ListenApi _api;
  final StreamController<ListenState> _states =
      StreamController<ListenState>.broadcast();
  ListenState? _latest;

  /// Test-only teardown. Production composition root does not call this.
  void dispose() {
    pigeon.ListenFlutterApi.setUp(null);
    _states.close();
  }

  @override
  Stream<ListenState> get states => _states.stream;

  @override
  void onListenStateChanged(pigeon.ListenStateDto state) => _accept(state);

  @override
  Future<ListenState> arm(String fallbackTitle) async {
    try {
      return _accept(await _api.armListen(fallbackTitle));
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'listenAudioSessionFailed' => const ListenEnterException(
          ListenEnterFailure.audioSession,
        ),
        _ => error,
      };
    }
  }

  @override
  Future<ListenState> enter(ListenPlan plan) async {
    try {
      return _accept(
        await _api.enterListen(
          pigeon.ListenPlanDto(
            orderedAssetIds: plan.orderedAssetIds,
            order: switch (plan.order) {
              OrderPolicy.newestFirst => pigeon.ListenOrderDto.newest,
              OrderPolicy.oldestFirst => pigeon.ListenOrderDto.oldest,
              OrderPolicy.shuffle => pigeon.ListenOrderDto.shuffle,
            },
            repeatOne: plan.repeatOne,
            fallbackTitle: plan.fallbackTitle,
          ),
        ),
      );
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'listenInvalidPlan' => const ListenEnterException(
          ListenEnterFailure.invalidPlan,
        ),
        'listenAudioSessionFailed' => const ListenEnterException(
          ListenEnterFailure.audioSession,
        ),
        _ => error,
      };
    }
  }

  @override
  Future<ListenExitResult> exit(int sessionId, ListenExitMode mode) async {
    // Swift already pushes the inactive state via onListenStateChanged.
    final result = await _api.exitListen(sessionId, _exitMode(mode));
    return ListenExitResult(
      sessionId: result.sessionId,
      assetId: result.assetId,
      positionSeconds: result.positionSeconds,
      wantsPlay: result.wantsPlay,
      handedOff: result.handedOff,
    );
  }

  @override
  Future<bool> play(int sessionId) => _api.playListen(sessionId);

  @override
  Future<bool> pause(int sessionId) => _api.pauseListen(sessionId);

  @override
  Future<bool> next(int sessionId) => _api.nextListen(sessionId);

  @override
  Future<bool> previous(int sessionId) => _api.previousListen(sessionId);

  @override
  Future<bool> setRepeatOne(int sessionId, bool repeatOne) =>
      _api.setListenRepeatOne(sessionId, repeatOne);

  @override
  Future<bool> seek(int sessionId, int playToken, double seconds) =>
      _api.seekListen(sessionId, playToken, seconds);

  @override
  Future<bool> playAsset(int sessionId, String assetId) =>
      _api.playListenAsset(sessionId, assetId);

  @override
  Future<ListenState> currentState() async =>
      _accept(await _api.getListenState());

  @override
  Future<List<String>?> currentOrder(int sessionId) async {
    final order = await _api.getListenOrder(sessionId);
    // The round may have changed while the answer was on its way.
    if (order == null ||
        order.sessionId != _latest?.sessionId ||
        order.round != _latest?.round) {
      return null;
    }
    return order.orderedAssetIds;
  }

  /// Pushes and replies use separate channels, so an older state can arrive
  /// last. Returns the newest state known.
  ListenState _accept(pigeon.ListenStateDto dto) {
    final latest = _latest;
    if (latest != null && dto.revision < latest.revision) return latest;
    final state = ListenState(
      sessionId: dto.sessionId,
      revision: dto.revision,
      phase: switch (dto.phase) {
        pigeon.ListenPhaseDto.inactive => ListenPhase.inactive,
        pigeon.ListenPhaseDto.awaitingPlan => ListenPhase.awaitingPlan,
        pigeon.ListenPhaseDto.loading => ListenPhase.loading,
        pigeon.ListenPhaseDto.playing => ListenPhase.playing,
        pigeon.ListenPhaseDto.buffering => ListenPhase.buffering,
        pigeon.ListenPhaseDto.paused => ListenPhase.paused,
        pigeon.ListenPhaseDto.blocked => ListenPhase.blocked,
      },
      blockReason: switch (dto.blockReason) {
        null => null,
        pigeon.ListenBlockReasonDto.notOnDevice =>
          ListenBlockReason.notOnDevice,
        pigeon.ListenBlockReasonDto.noAudio => ListenBlockReason.noAudio,
        pigeon.ListenBlockReasonDto.assetMissing =>
          ListenBlockReason.assetMissing,
        pigeon.ListenBlockReasonDto.playbackFailed =>
          ListenBlockReason.playbackFailed,
      },
      round: dto.round,
      position: dto.position,
      playToken: dto.playToken,
      assetId: dto.assetId,
      positionSeconds: dto.positionSeconds,
      durationSeconds: dto.durationSeconds,
      repeatOne: dto.repeatOne,
      wantsPlay: dto.wantsPlay,
    );
    _latest = state;
    final isNewer = latest == null || state.revision > latest.revision;
    if (isNewer && !_states.isClosed) _states.add(state);
    return state;
  }

  static pigeon.ListenExitModeDto _exitMode(ListenExitMode mode) {
    return switch (mode) {
      ListenExitMode.continueAndHandoff =>
        pigeon.ListenExitModeDto.continueAndHandoff,
      ListenExitMode.pauseAndHandoff =>
        pigeon.ListenExitModeDto.pauseAndHandoff,
      ListenExitMode.discard => pigeon.ListenExitModeDto.discard,
    };
  }
}
