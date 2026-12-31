import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/playback/playback_intent.dart';
import 'package:waketok/features/main_browse/feed_media_request_gate.dart';
import 'package:waketok/features/main_browse/playback_activation_source.dart';
import 'package:waketok/features/main_browse/playback_coordinator.dart';

import '../../library_smoke/fake_playback_repository.dart';

/// Cap 40.3: Listen hold (§3.5) — stricter than Cap 38 list-reset hold.

const _allowed = SystemPlaybackPermission(
  isForegroundLifecycle: true,
  isCurrentPage: true,
  isL2ReadyVideo: true,
  isSurfaceReady: true,
  transitionBlocksPlayback: false,
  hasHardPlaybackFailure: false,
);

class _GatedPlayback extends FakePlaybackRepository {
  Completer<void>? seekGate;

  @override
  Future<void> seek(double positionSeconds) async {
    await super.seek(positionSeconds);
    await seekGate?.future;
  }
}

class _Rig {
  _Rig() {
    coordinator = PlaybackCoordinator(
      playback: playback,
      systemStops: systemStops.stream,
    );
    generation = gate.begin();
  }

  final playback = _GatedPlayback();
  final systemStops = StreamController<String>.broadcast();
  final gate = FeedMediaRequestGate();
  late final PlaybackCoordinator coordinator;
  late int generation;

  int get pauseCount => playback.calls.where((c) => c == 'pause').length;

  int get playCount => playback.calls
      .where((c) => c == 'play' || c == 'playFromCurrentPosition')
      .length;

  Future<void> becomeCurrent({
    String id = 'a',
    PlaybackActivationSource source = PlaybackActivationSource.navigation,
  }) {
    return coordinator.onVideoBecomeCurrent(
      assetIdentifier: id,
      displayGeneration: generation,
      displayGate: gate,
      permission: _allowed,
      muted: false,
      activationSource: source,
    );
  }

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }
}

void main() {
  test('T-40.3-H1 beginListenHold pauses once then blocks Browse pause',
      () async {
    final rig = _Rig();
    await rig.becomeCurrent();
    await rig.settle();
    final before = rig.pauseCount;

    rig.coordinator.beginListenHold();
    await rig.settle();
    expect(rig.coordinator.isListenHeld, isTrue);
    expect(rig.pauseCount, before + 1);

    await rig.coordinator.onLeaveCurrent();
    await rig.settle();
    expect(rig.pauseCount, before + 1);

    await rig.coordinator.onLeaveForeground(
      assetIdentifier: 'a',
      displayGeneration: rig.generation,
      displayGate: rig.gate,
    );
    await rig.settle();
    expect(rig.pauseCount, before + 1);
  });

  test('T-40.3-H2 ops enqueued before hold emit no pause when they run',
      () async {
    final rig = _Rig();
    await rig.becomeCurrent();
    await rig.settle();

    final seekGate = Completer<void>();
    rig.playback.seekGate = seekGate;
    unawaited(
      rig.coordinator.onUserScrubComplete(
        assetIdentifier: 'a',
        displayGeneration: rig.generation,
        displayGate: rig.gate,
        positionSeconds: 1,
        permission: _allowed,
        muted: false,
      ),
    );
    await rig.settle();
    final pendingLeave = rig.coordinator.onLeaveCurrent();
    final beforeLock = rig.pauseCount;
    rig.coordinator.beginListenHold();
    await rig.settle();
    final afterLock = rig.pauseCount;
    expect(afterLock, beforeLock + 1);

    seekGate.complete();
    await pendingLeave;
    await rig.settle();
    expect(rig.pauseCount, afterLock);
  });

  test('T-40.3-H3 listenHandoff while held emits nothing; after release no seek0',
      () async {
    final rig = _Rig();
    await rig.becomeCurrent();
    await rig.settle();
    rig.coordinator.beginListenHold();
    rig.coordinator.setListenExitIntent(wantsPlay: true);
    await rig.settle();
    final pauses = rig.pauseCount;
    final plays = rig.playCount;
    final intents = rig.playback.intentCalls.length;
    final seeks = rig.playback.calls.where((c) => c.startsWith('seek')).length;

    rig.generation = rig.gate.begin();
    await rig.becomeCurrent(
      id: 'b',
      source: PlaybackActivationSource.listenHandoff,
    );
    await rig.settle();
    expect(rig.coordinator.isListenHeld, isTrue);
    expect(rig.coordinator.userIntentWantsPlay, isTrue);
    expect(rig.pauseCount, pauses);
    expect(rig.playCount, plays);
    expect(rig.playback.intentCalls.length, intents);
    expect(
      rig.playback.calls.where((c) => c.startsWith('seek')).length,
      seeks,
    );

    rig.coordinator.releaseListenHold();
    rig.generation = rig.gate.begin();
    await rig.becomeCurrent(
      id: 'b',
      source: PlaybackActivationSource.listenHandoff,
    );
    await rig.settle();
    expect(rig.coordinator.isListenHeld, isFalse);
    expect(rig.coordinator.userIntentWantsPlay, isTrue);
    expect(
      rig.playback.calls.where((c) => c.startsWith('seek:0')),
      isEmpty,
    );
  });

  test('T-40.3-H3b navigation while held does not release or emit Browse cmds',
      () async {
    final rig = _Rig();
    await rig.becomeCurrent();
    await rig.settle();
    rig.coordinator.beginListenHold();
    await rig.settle();
    final pauses = rig.pauseCount;
    final plays = rig.playCount;
    final intents = rig.playback.intentCalls.length;

    rig.generation = rig.gate.begin();
    await rig.becomeCurrent(
      id: 'b',
      source: PlaybackActivationSource.navigation,
    );
    await rig.settle();

    expect(rig.coordinator.isListenHeld, isTrue);
    expect(rig.pauseCount, pauses);
    expect(rig.playCount, plays);
    expect(rig.playback.intentCalls.length, intents);
  });

  test(
    'T-40.3-H3c onLeaveCurrent queued while held emits no pause after release',
    () async {
      final rig = _Rig();
      await rig.becomeCurrent();
      await rig.settle();
      rig.coordinator.beginListenHold();
      await rig.settle();
      final pauses = rig.pauseCount;

      final leave = rig.coordinator.onLeaveCurrent();
      rig.coordinator.releaseListenHold();
      await leave;
      await rig.settle();
      expect(rig.pauseCount, pauses);
    },
  );

  test('T-40.3-H4 Create while held marks pause intent without Host pause',
      () async {
    final rig = _Rig();
    await rig.becomeCurrent();
    await rig.settle();
    rig.coordinator.beginListenHold();
    await rig.settle();
    final pauses = rig.pauseCount;

    await rig.coordinator.onBrowseCoverOpened();
    await rig.settle();
    expect(rig.coordinator.userIntentWantsPlay, isFalse);
    expect(rig.pauseCount, pauses);
  });

  test('T-40.3-H5 after release, stale onLeaveCurrent does not pause',
      () async {
    final rig = _Rig();
    await rig.becomeCurrent();
    await rig.settle();
    rig.coordinator.beginListenHold();
    final leave = rig.coordinator.onLeaveCurrent();
    rig.coordinator.releaseListenHold();
    await leave;
    await rig.settle();
    expect(rig.pauseCount, 1);
  });
}
