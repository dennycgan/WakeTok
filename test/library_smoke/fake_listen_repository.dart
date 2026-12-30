import 'dart:async';

import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/listen/unsupported_listen_repository.dart';

/// Controllable Listen repository matching Swift Cap 40 rules for unit tests.
///
/// - Every [arm] bumps sessionId.
/// - [enter] after arm keeps sessionId; [enter] without arm bumps it.
/// - Stale [exit] returns empty assetId and leaves state unchanged.
/// - [pause] sets wantsPlay false.
class FakeListenRepository extends UnsupportedListenRepository {
  final List<String> calls = <String>[];
  final List<ListenPlan> plans = <ListenPlan>[];
  final List<(int, ListenExitMode)> exits = <(int, ListenExitMode)>[];

  Completer<void>? armHold;
  Completer<void>? enterHold;
  ListenEnterFailure? armFailure;
  ListenEnterFailure? enterFailure;
  bool enterThrowsInvalidPlan = false;

  ListenState _state = ListenState.inactive;
  int _nextSessionId = 0;
  bool _awaitingPlan = false;

  final _controller = StreamController<ListenState>.broadcast();

  ListenState get debugState => _state;

  @override
  Stream<ListenState> get states => _controller.stream;

  @override
  Future<ListenState> currentState() async => _state;

  @override
  Future<ListenState> arm(String fallbackTitle) async {
    calls.add('arm:$fallbackTitle');
    await armHold?.future;
    final failure = armFailure;
    if (failure != null) {
      throw ListenEnterException(failure);
    }
    _nextSessionId += 1;
    _awaitingPlan = true;
    _state = ListenState(
      sessionId: _nextSessionId,
      revision: _state.revision + 1,
      phase: ListenPhase.awaitingPlan,
      round: 0,
      position: 0,
      playToken: _state.playToken + 1,
      positionSeconds: 0,
      durationSeconds: 0,
      repeatOne: false,
      wantsPlay: true,
      assetId: _state.assetId,
    );
    _controller.add(_state);
    return _state;
  }

  @override
  Future<ListenState> enter(ListenPlan plan) async {
    calls.add('enter');
    plans.add(plan);
    await enterHold?.future;
    if (enterThrowsInvalidPlan) {
      throw const ListenEnterException(ListenEnterFailure.invalidPlan);
    }
    final failure = enterFailure;
    if (failure != null) {
      throw ListenEnterException(failure);
    }
    final fromArm = _awaitingPlan;
    if (fromArm) {
      _awaitingPlan = false;
    } else {
      _nextSessionId += 1;
    }
    _state = ListenState(
      sessionId: fromArm ? _state.sessionId : _nextSessionId,
      revision: _state.revision + 1,
      phase: ListenPhase.playing,
      round: 1,
      position: 0,
      playToken: _state.playToken + 1,
      assetId: plan.orderedAssetIds.first,
      positionSeconds: 0,
      durationSeconds: 5,
      repeatOne: plan.repeatOne,
      wantsPlay: fromArm ? _state.wantsPlay : true,
    );
    _controller.add(_state);
    return _state;
  }

  @override
  Future<ListenExitResult> exit(int sessionId, ListenExitMode mode) async {
    calls.add('exit:${mode.name}');
    exits.add((sessionId, mode));
    if (!_state.isActive || sessionId != _state.sessionId) {
      return ListenExitResult(
        sessionId: sessionId,
        assetId: null,
        positionSeconds: 0,
        wantsPlay: false,
        handedOff: false,
      );
    }
    final assetId = _state.assetId;
    // Cap 40 §3.3: awaitingPlan handoff with a landing asset returns
    // wantsPlay=false. With no asset yet, keep the current wantsPlay (Swift).
    final wantsPlay =
        (_awaitingPlan && assetId != null) ? false : _state.wantsPlay;
    final handedOff = mode != ListenExitMode.discard && assetId != null;
    _awaitingPlan = false;
    _state = ListenState.inactive;
    _controller.add(_state);
    return ListenExitResult(
      sessionId: sessionId,
      assetId: assetId,
      positionSeconds: 1.5,
      wantsPlay: wantsPlay,
      handedOff: handedOff,
    );
  }

  @override
  Future<bool> pause(int sessionId) async {
    calls.add('pause');
    if (!_state.isActive || sessionId != _state.sessionId) {
      return false;
    }
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: _awaitingPlan ? ListenPhase.awaitingPlan : ListenPhase.paused,
      round: _state.round,
      position: _state.position,
      playToken: _state.playToken,
      assetId: _state.assetId,
      positionSeconds: _state.positionSeconds,
      durationSeconds: _state.durationSeconds,
      repeatOne: _state.repeatOne,
      wantsPlay: false,
      blockReason: _state.blockReason,
    );
    _controller.add(_state);
    return true;
  }

  @override
  Future<bool> play(int sessionId) async {
    calls.add('play');
    if (!_state.isActive || sessionId != _state.sessionId) {
      return false;
    }
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: _awaitingPlan ? ListenPhase.awaitingPlan : ListenPhase.playing,
      round: _state.round,
      position: _state.position,
      playToken: _state.playToken,
      assetId: _state.assetId,
      positionSeconds: _state.positionSeconds,
      durationSeconds: _state.durationSeconds,
      repeatOne: _state.repeatOne,
      wantsPlay: true,
      blockReason: _state.blockReason,
    );
    _controller.add(_state);
    return true;
  }

  /// Move the sounding item for exit-restore tests (after a successful enter).
  void debugSetCurrentAsset(String assetId, {required bool wantsPlay}) {
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: ListenPhase.playing,
      round: _state.round,
      position: 0,
      playToken: _state.playToken,
      assetId: assetId,
      positionSeconds: 2,
      durationSeconds: 5,
      repeatOne: _state.repeatOne,
      wantsPlay: wantsPlay,
    );
    _controller.add(_state);
  }

  void dispose() {
    unawaited(_controller.close());
  }
}
