import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/platform/generated/waketok_listen_api.g.dart' as pigeon;
import 'package:waketok/platform/listen_gateway.dart';

class _FakeListenApi extends Fake implements pigeon.ListenApi {
  pigeon.ListenStateDto state = _dto(revision: 0);
  pigeon.ListenRoundOrderDto? order;
  pigeon.ListenPlanDto? plan;
  String? enterErrorCode;
  String? armErrorCode;
  pigeon.ListenExitResultDto? exitResult;
  (int, pigeon.ListenExitModeDto)? lastExit;
  (int, String)? lastPlayAsset;

  @override
  Future<pigeon.ListenStateDto> armListen(String fallbackTitle) async {
    final code = armErrorCode;
    if (code != null) throw PlatformException(code: code);
    return state;
  }

  @override
  Future<pigeon.ListenStateDto> enterListen(pigeon.ListenPlanDto plan) async {
    this.plan = plan;
    final code = enterErrorCode;
    if (code != null) throw PlatformException(code: code);
    return state;
  }

  @override
  Future<pigeon.ListenExitResultDto> exitListen(
    int sessionId,
    pigeon.ListenExitModeDto mode,
  ) async {
    lastExit = (sessionId, mode);
    return exitResult ??
        pigeon.ListenExitResultDto(
          sessionId: sessionId,
          assetId: 'a',
          positionSeconds: 1.25,
          wantsPlay: true,
          handedOff: mode == pigeon.ListenExitModeDto.continueAndHandoff,
        );
  }

  @override
  Future<bool> playListenAsset(int sessionId, String assetId) async {
    lastPlayAsset = (sessionId, assetId);
    return true;
  }

  @override
  Future<pigeon.ListenStateDto> getListenState() async => state;

  @override
  Future<pigeon.ListenRoundOrderDto?> getListenOrder(int sessionId) async =>
      order;
}

pigeon.ListenStateDto _dto({
  required int revision,
  int sessionId = 1,
  int round = 0,
  pigeon.ListenPhaseDto phase = pigeon.ListenPhaseDto.playing,
  pigeon.ListenBlockReasonDto? blockReason,
  bool wantsPlay = true,
}) {
  return pigeon.ListenStateDto(
    sessionId: sessionId,
    revision: revision,
    phase: phase,
    blockReason: blockReason,
    round: round,
    position: 2,
    playToken: 7,
    assetId: 'a',
    positionSeconds: 1.5,
    durationSeconds: 9,
    repeatOne: true,
    wantsPlay: wantsPlay,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeListenApi api;
  late ListenGateway gateway;
  late List<ListenState> states;

  setUp(() {
    api = _FakeListenApi();
    gateway = ListenGateway(api: api);
    states = [];
    gateway.states.listen(states.add);
    addTearDown(gateway.dispose);
  });

  test('maps every state field including wantsPlay', () async {
    gateway.onListenStateChanged(
      _dto(
        revision: 3,
        round: 4,
        phase: pigeon.ListenPhaseDto.blocked,
        blockReason: pigeon.ListenBlockReasonDto.noAudio,
        wantsPlay: false,
      ),
    );
    await pumpEventQueue();
    final state = states.single;
    expect(state.sessionId, 1);
    expect(state.revision, 3);
    expect(state.phase, ListenPhase.blocked);
    expect(state.blockReason, ListenBlockReason.noAudio);
    expect(state.round, 4);
    expect(state.position, 2);
    expect(state.playToken, 7);
    expect(state.assetId, 'a');
    expect(state.positionSeconds, 1.5);
    expect(state.durationSeconds, 9);
    expect(state.repeatOne, isTrue);
    expect(state.wantsPlay, isFalse);
  });

  test('phases and reasons keep their names', () async {
    var revision = 1;
    for (final phase in pigeon.ListenPhaseDto.values) {
      for (final reason in pigeon.ListenBlockReasonDto.values) {
        gateway.onListenStateChanged(
          _dto(revision: revision++, phase: phase, blockReason: reason),
        );
        await pumpEventQueue();
        expect(states.last.phase.name, phase.name);
        expect(states.last.blockReason!.name, reason.name);
      }
    }
  });

  test('drops an older state from a push or a reply', () async {
    gateway.onListenStateChanged(_dto(revision: 5));
    gateway.onListenStateChanged(_dto(revision: 4));
    api.state = _dto(revision: 3, phase: pigeon.ListenPhaseDto.paused);
    final current = await gateway.currentState();
    await pumpEventQueue();
    expect(states.map((state) => state.revision), [5]);
    expect(current.revision, 5);
    expect(current.phase, ListenPhase.playing);
  });

  test('drops an order of another session or round', () async {
    gateway.onListenStateChanged(_dto(revision: 1, sessionId: 2, round: 1));
    pigeon.ListenRoundOrderDto order(int sessionId, int round) =>
        pigeon.ListenRoundOrderDto(
          sessionId: sessionId,
          round: round,
          orderedAssetIds: ['b', 'a'],
        );
    api.order = order(1, 1);
    expect(await gateway.currentOrder(2), isNull);
    api.order = order(2, 0);
    expect(await gateway.currentOrder(2), isNull);
    api.order = null;
    expect(await gateway.currentOrder(2), isNull);
    api.order = order(2, 1);
    expect(await gateway.currentOrder(2), ['b', 'a']);
  });

  test('enter sends the plan and maps errors', () async {
    const plan = ListenPlan(
      orderedAssetIds: ['a', 'b'],
      order: OrderPolicy.oldestFirst,
      repeatOne: true,
      fallbackTitle: 'Video',
    );
    await gateway.enter(plan);
    expect(api.plan!.orderedAssetIds, ['a', 'b']);
    expect(api.plan!.order, pigeon.ListenOrderDto.oldest);
    expect(api.plan!.repeatOne, isTrue);
    expect(api.plan!.fallbackTitle, 'Video');

    for (final (code, failure) in [
      ('listenInvalidPlan', ListenEnterFailure.invalidPlan),
      ('listenAudioSessionFailed', ListenEnterFailure.audioSession),
    ]) {
      api.enterErrorCode = code;
      await expectLater(
        gateway.enter(plan),
        throwsA(
          isA<ListenEnterException>().having(
            (error) => error.failure,
            'failure',
            failure,
          ),
        ),
      );
    }
    api.enterErrorCode = 'other';
    await expectLater(gateway.enter(plan), throwsA(isA<PlatformException>()));
  });

  test('arm maps audio session failure', () async {
    api.armErrorCode = 'listenAudioSessionFailed';
    await expectLater(
      gateway.arm('Video'),
      throwsA(
        isA<ListenEnterException>().having(
          (error) => error.failure,
          'failure',
          ListenEnterFailure.audioSession,
        ),
      ),
    );
  });

  test('exit and playAsset forward the new contract', () async {
    api.state = _dto(revision: 9, phase: pigeon.ListenPhaseDto.inactive);
    final result = await gateway.exit(3, ListenExitMode.pauseAndHandoff);
    expect(api.lastExit, (3, pigeon.ListenExitModeDto.pauseAndHandoff));
    expect(result.sessionId, 3);
    expect(result.assetId, 'a');
    expect(result.handedOff, isFalse);
    expect(await gateway.playAsset(3, 'x'), isTrue);
    expect(api.lastPlayAsset, (3, 'x'));
  });
}
