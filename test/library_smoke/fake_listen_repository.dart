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
  Completer<void>? exitHold;
  Completer<void>? playAssetHold;
  Completer<void>? orderHold;
  ListenEnterFailure? armFailure;
  ListenEnterFailure? enterFailure;
  bool enterThrowsInvalidPlan = false;

  /// When non-null, [next] returns this value (default advances within plan).
  bool? nextResult;

  /// When non-null, [currentOrder] returns this list (null means return null).
  List<String>? orderOverride;
  bool orderReturnsNull = false;

  /// Sequential [currentOrder] answers (consumed once). A null entry returns
  /// null. After the list is exhausted, falls through to [orderOverride] /
  /// [orderReturnsNull] / in-memory round.
  List<List<String>?>? orderScript;

  ListenState _state = ListenState.inactive;
  int _nextSessionId = 0;
  bool _awaitingPlan = false;
  List<String> _roundIds = const [];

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
    _roundIds = List<String>.from(plan.orderedAssetIds);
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
    await exitHold?.future;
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

  @override
  Future<bool> next(int sessionId) async {
    calls.add('next');
    if (!_state.isActive || sessionId != _state.sessionId || _awaitingPlan) {
      return false;
    }
    final forced = nextResult;
    if (forced != null) {
      return forced;
    }
    if (_roundIds.isEmpty) {
      return false;
    }
    final atEnd = _state.position >= _roundIds.length - 1;
    if (atEnd) {
      // Cross-round: bump round, keep ids unless test overrides order.
      final nextRound = _state.round + 1;
      _state = ListenState(
        sessionId: _state.sessionId,
        revision: _state.revision + 1,
        phase: ListenPhase.playing,
        round: nextRound,
        position: 0,
        playToken: _state.playToken + 1,
        assetId: _roundIds.first,
        positionSeconds: 0,
        durationSeconds: 5,
        repeatOne: _state.repeatOne,
        wantsPlay: true,
      );
      _controller.add(_state);
      return true;
    }
    final nextPos = _state.position + 1;
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: ListenPhase.playing,
      round: _state.round,
      position: nextPos,
      playToken: _state.playToken + 1,
      assetId: _roundIds[nextPos],
      positionSeconds: 0,
      durationSeconds: 5,
      repeatOne: _state.repeatOne,
      wantsPlay: true,
    );
    _controller.add(_state);
    return true;
  }

  @override
  Future<bool> seek(int sessionId, int playToken, double seconds) async {
    calls.add('seek:$seconds');
    if (!_state.isActive ||
        sessionId != _state.sessionId ||
        playToken != _state.playToken) {
      return false;
    }
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: _state.phase,
      round: _state.round,
      position: _state.position,
      playToken: _state.playToken,
      assetId: _state.assetId,
      positionSeconds: seconds,
      durationSeconds: _state.durationSeconds,
      repeatOne: _state.repeatOne,
      wantsPlay: _state.wantsPlay,
      blockReason: _state.blockReason,
    );
    _controller.add(_state);
    return true;
  }

  /// When non-null, [setRepeatOne] returns this without changing state.
  bool? setRepeatOneResult;

  @override
  Future<bool> setRepeatOne(int sessionId, bool repeatOne) async {
    calls.add('setRepeatOne:$repeatOne');
    final forced = setRepeatOneResult;
    if (forced != null) {
      return forced;
    }
    if (!_state.isActive || sessionId != _state.sessionId) {
      return false;
    }
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: _state.phase,
      round: _state.round,
      position: _state.position,
      playToken: _state.playToken,
      assetId: _state.assetId,
      positionSeconds: _state.positionSeconds,
      durationSeconds: _state.durationSeconds,
      repeatOne: repeatOne,
      wantsPlay: _state.wantsPlay,
      blockReason: _state.blockReason,
    );
    _controller.add(_state);
    return true;
  }

  @override
  Future<bool> previous(int sessionId) async {
    calls.add('previous');
    if (!_state.isActive || sessionId != _state.sessionId || _awaitingPlan) {
      return false;
    }
    if (_roundIds.isEmpty || _state.position <= 0) {
      return false;
    }
    final nextPos = _state.position - 1;
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: ListenPhase.playing,
      round: _state.round,
      position: nextPos,
      playToken: _state.playToken + 1,
      assetId: _roundIds[nextPos],
      positionSeconds: 0,
      durationSeconds: 5,
      repeatOne: _state.repeatOne,
      wantsPlay: true,
    );
    _controller.add(_state);
    return true;
  }

  @override
  Future<bool> playAsset(int sessionId, String assetId) async {
    calls.add('playAsset:$assetId');
    await playAssetHold?.future;
    if (!_state.isActive || sessionId != _state.sessionId || _awaitingPlan) {
      return false;
    }
    final index = _roundIds.indexOf(assetId);
    if (index < 0) {
      return false;
    }
    if (_state.assetId == assetId) {
      _state = ListenState(
        sessionId: _state.sessionId,
        revision: _state.revision + 1,
        phase: ListenPhase.playing,
        round: _state.round,
        position: index,
        playToken: _state.playToken,
        assetId: assetId,
        positionSeconds: _state.positionSeconds,
        durationSeconds: _state.durationSeconds,
        repeatOne: _state.repeatOne,
        wantsPlay: true,
      );
      _controller.add(_state);
      return true;
    }
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: ListenPhase.playing,
      round: _state.round,
      position: index,
      playToken: _state.playToken + 1,
      assetId: assetId,
      positionSeconds: 0,
      durationSeconds: 5,
      repeatOne: _state.repeatOne,
      wantsPlay: true,
    );
    _controller.add(_state);
    return true;
  }

  @override
  Future<List<String>?> currentOrder(int sessionId) async {
    calls.add('currentOrder');
    await orderHold?.future;
    final script = orderScript;
    if (script != null && script.isNotEmpty) {
      final next = script.removeAt(0);
      return next == null ? null : List<String>.from(next);
    }
    if (orderReturnsNull) {
      return null;
    }
    if (orderOverride != null) {
      return List<String>.from(orderOverride!);
    }
    if (!_state.isActive || sessionId != _state.sessionId) {
      return null;
    }
    return List<String>.from(_roundIds);
  }

  /// Move the sounding item for exit-restore tests (after a successful enter).
  void debugSetCurrentAsset(String assetId, {required bool wantsPlay}) {
    final index = _roundIds.indexOf(assetId);
    _state = ListenState(
      sessionId: _state.sessionId,
      revision: _state.revision + 1,
      phase: ListenPhase.playing,
      round: _state.round,
      position: index >= 0 ? index : _state.position,
      playToken: _state.playToken + 1,
      assetId: assetId,
      positionSeconds: 2,
      durationSeconds: 5,
      repeatOne: _state.repeatOne,
      wantsPlay: wantsPlay,
    );
    _controller.add(_state);
  }

  /// Emit an arbitrary active state (cross-round / foreign session tests).
  void debugEmitState(ListenState state, {List<String>? roundIds}) {
    if (roundIds != null) {
      _roundIds = List<String>.from(roundIds);
    }
    _awaitingPlan = state.phase == ListenPhase.awaitingPlan;
    _state = state;
    _controller.add(_state);
  }

  void dispose() {
    unawaited(_controller.close());
  }
}
