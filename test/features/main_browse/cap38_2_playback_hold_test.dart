import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/playback/playback_intent.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/features/main_browse/feed_media_request_gate.dart';
import 'package:waketok/features/main_browse/playback_activation_source.dart';
import 'package:waketok/features/main_browse/playback_coordinator.dart';

import '../../library_smoke/fake_playback_repository.dart';

/// Cap 38.2: the coordinator hold that keeps every page silent from the reset
/// tap until the landing item of the new list is activated.

const _allowed = SystemPlaybackPermission(
  isForegroundLifecycle: true,
  isCurrentPage: true,
  isL2ReadyVideo: true,
  isSurfaceReady: true,
  transitionBlocksPlayback: false,
  hasHardPlaybackFailure: false,
);

class _GatedPlayback extends FakePlaybackRepository {
  Completer<void>? muteGate;
  Completer<void>? seekGate;

  @override
  Future<void> setMute(bool muted) async {
    await super.setMute(muted);
    await muteGate?.future;
  }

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

  int get playCount => playback.calls
      .where((c) => c == 'play' || c == 'playFromCurrentPosition')
      .length;

  Future<void> becomeCurrent({
    String id = 'a',
    int? displayGeneration,
    PlaybackActivationSource source = PlaybackActivationSource.navigation,
    bool coverOpen = false,
  }) {
    return coordinator.onVideoBecomeCurrent(
      assetIdentifier: id,
      displayGeneration: displayGeneration ?? generation,
      displayGate: gate,
      permission: _allowed,
      muted: false,
      activationSource: source,
      browseCoverOpen: coverOpen,
    );
  }

  Future<void> tap({String id = 'a'}) {
    return coordinator.onUserTapTogglePlay(
      assetIdentifier: id,
      displayGeneration: generation,
      displayGate: gate,
      permission: _allowed,
      muted: false,
    );
  }

  Future<void> scrub() {
    return coordinator.onUserScrubComplete(
      assetIdentifier: 'a',
      displayGeneration: generation,
      displayGate: gate,
      positionSeconds: 4,
      permission: _allowed,
      muted: false,
    );
  }

  /// What the Feed does when it first shows the new list.
  void activateLanding({int roundEpoch = 2}) {
    generation = gate.begin();
    coordinator.activateListResetLanding(
      roundEpoch: roundEpoch,
      displayGeneration: generation,
    );
  }

  void emitPosition(String id, double seconds) {
    playback.emitRuntimeEvent(
      PlaybackRuntimeEvent(
        planId: 'p',
        currentItemIdentifier: id,
        currentIndex: 0,
        playbackPositionSeconds: seconds,
        playbackState: PlaybackRuntimeState.playing,
      ),
    );
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _Rig rig;

  setUp(() async {
    rig = _Rig();
    await rig.becomeCurrent();
    expect(rig.playCount, 1);
    rig.playback.calls.clear();
  });

  test('T-38.2-12a hold pauses at once and no entry can play', () async {
    rig.coordinator.beginListResetHold();
    expect(rig.playback.calls, ['pause'], reason: 'not queued');

    await rig.becomeCurrent();
    await rig.becomeCurrent(source: PlaybackActivationSource.settingsResume);
    await rig.tap();
    await rig.scrub();
    await rig.coordinator.onLeaveForeground(
      assetIdentifier: 'a',
      displayGeneration: rig.generation,
      displayGate: rig.gate,
    );
    expect(rig.coordinator.isForegroundLifecycle, isFalse);
    await rig.coordinator.onForegroundResumeSync(
      assetIdentifier: 'a',
      displayGeneration: rig.generation,
      displayGate: rig.gate,
      permission: _allowed,
      muted: false,
    );
    expect(rig.coordinator.isForegroundLifecycle, isTrue);
    await rig.coordinator.onTransitionHandoffResume(
      assetIdentifier: 'a',
      isStillCurrentPage: () => true,
      permission: _allowed,
      muted: false,
    );
    rig.systemStops.add('a');
    await _settle();

    expect(rig.playCount, 0);
    expect(rig.playback.calls.where((c) => c.startsWith('seek')), isEmpty);
    expect(
      rig.playback.calls.where((c) => c.startsWith('setPlaybackIntent')),
      isEmpty,
    );
    expect(rig.coordinator.userIntentWantsPlay, isTrue);
  });

  test(
    'T-38.2-12b an operation stopped in setMute does not play later',
    () async {
      final muteGate = rig.playback.muteGate = Completer<void>();
      unawaited(rig.becomeCurrent());
      await _settle();
      expect(rig.playback.calls.last, 'setMute:false');

      rig.coordinator.beginListResetHold();
      rig.coordinator.commitListReset(
        landingRoundEpoch: 2,
        pausedByUser: false,
      );
      // Keep the display gate current, so only the reset epoch can stop it.
      rig.coordinator.activateListResetLanding(
        roundEpoch: 2,
        displayGeneration: rig.generation,
      );
      expect(rig.coordinator.isListResetHeld, isFalse);
      muteGate.complete();
      await _settle();

      expect(rig.playCount, 0);
    },
  );

  test(
    'T-38.2-18e a scrub seek that returns after the tap does not play',
    () async {
      final seekGate = rig.playback.seekGate = Completer<void>();
      unawaited(rig.scrub());
      await _settle();
      expect(rig.playback.calls.last, 'seek:4.0');

      rig.coordinator.beginListResetHold();
      expect(rig.playback.calls.last, 'pause', reason: 'queue is still busy');
      seekGate.complete();
      await _settle();
      expect(rig.playCount, 0);

      // The same holds if the hold already ended before the seek returned.
      rig.coordinator.releaseListResetHold();
      final secondGate = rig.playback.seekGate = Completer<void>();
      unawaited(rig.scrub());
      await _settle();
      rig.coordinator
        ..beginListResetHold()
        ..releaseListResetHold();
      secondGate.complete();
      await _settle();
      expect(rig.playCount, 0);
    },
  );

  test(
    'T-38.2-18a a play from the old page after the commit is dropped',
    () async {
      rig.coordinator.beginListResetHold();
      rig.coordinator.commitListReset(landingRoundEpoch: 2, pausedByUser: true);
      expect(rig.coordinator.hasPendingListResetLanding, isTrue);

      await rig.becomeCurrent();
      expect(rig.playCount, 0);

      rig.activateLanding();
      await rig.becomeCurrent(id: 'n');
      expect(rig.playCount, 0, reason: 'paused during the reset');
      expect(rig.playback.intentCalls.last.wantsPlay, isFalse);
      expect(rig.playback.calls.last, 'pause');
    },
  );

  test('T-38.2-13 a pause lasts for the landing item only', () async {
    rig.coordinator.beginListResetHold();
    rig.coordinator.commitListReset(landingRoundEpoch: 2, pausedByUser: true);
    rig.activateLanding();
    final landing = rig.generation;
    expect(rig.coordinator.isPausedListResetLanding(landing), isTrue);
    await rig.becomeCurrent();
    expect(rig.playCount, 0);

    await rig.tap();
    expect(rig.playCount, 1, reason: 'the user can still start it');
    await rig.becomeCurrent();
    expect(rig.playCount, 2, reason: 'a later sync keeps that choice');

    rig.coordinator.clearPausedListResetLanding();
    rig.generation = rig.gate.begin();
    await rig.becomeCurrent(id: 'b');
    expect(rig.playCount, 3);
    rig.generation = rig.gate.begin();
    await rig.becomeCurrent();
    expect(rig.playCount, 4, reason: 'back on the landing item');
  });

  test('T-38.2-14 a pause from before the reset does not carry over', () async {
    await rig.tap();
    expect(rig.coordinator.userIntentWantsPlay, isFalse);
    rig.coordinator.beginListResetHold();
    rig.coordinator.commitListReset(landingRoundEpoch: 2, pausedByUser: false);
    expect(rig.coordinator.userIntentWantsPlay, isTrue);
    rig.activateLanding();
    await rig.becomeCurrent();
    expect(rig.playCount, 1);
    expect(rig.playback.intentCalls.last.startsNewNavigationActivation, isTrue);
  });

  test(
    'T-38.2-18b an empty, failed or superseded reset ends the hold',
    () async {
      for (final end in <void Function()>[
        () => rig.coordinator.commitListReset(
          landingRoundEpoch: null,
          pausedByUser: true,
        ),
        () => rig.coordinator.releaseListResetHold(),
      ]) {
        rig.playback.calls.clear();
        rig.coordinator.beginListResetHold();
        end();
        expect(rig.coordinator.isListResetHeld, isFalse);
        expect(rig.coordinator.userIntentWantsPlay, isTrue);
        rig.generation = rig.gate.begin();
        await rig.becomeCurrent(id: 'other');
        expect(rig.playCount, 1);
      }
    },
  );

  test('T-38.2-18c another list before activation drops the pause', () async {
    var notifications = 0;
    rig.coordinator.beginListResetHold();
    rig.coordinator.commitListReset(landingRoundEpoch: 2, pausedByUser: true);
    rig.coordinator.addListener(() => notifications += 1);

    rig.activateLanding(roundEpoch: 3);
    expect(notifications, 0, reason: 'activation runs during build');
    expect(rig.coordinator.isListResetHeld, isFalse);
    expect(rig.coordinator.userIntentWantsPlay, isTrue);
    expect(rig.coordinator.isPausedListResetLanding(rig.generation), isFalse);
    await _settle();
    expect(notifications, 1);

    await rig.becomeCurrent(id: 'n');
    expect(rig.playCount, 1);
  });

  test(
    'T-38.2-15a the commit forgets both sources of an old position',
    () async {
      rig.emitPosition('a', 9);
      await _settle();
      rig.coordinator.beginListResetHold();
      rig.coordinator.onSettingsLeave(currentAssetId: 'a');
      expect(rig.coordinator.debugSettingsLeavePlayheadSeconds, 9);
      rig.emitPosition('a', 10);
      await _settle();
      rig.coordinator.commitListReset(
        landingRoundEpoch: 2,
        pausedByUser: false,
      );
      expect(rig.coordinator.debugSettingsLeaveAssetId, isNull);

      rig.activateLanding();
      await rig.becomeCurrent();
      rig.coordinator.onSettingsLeave(currentAssetId: 'a');
      expect(rig.coordinator.debugSettingsLeavePlayheadSeconds, isNull);
    },
  );

  test(
    'a cover opened between commit and activation counts as a pause',
    () async {
      rig.coordinator.beginListResetHold();
      rig.coordinator.commitListReset(
        landingRoundEpoch: 2,
        pausedByUser: false,
      );
      await rig.coordinator.onBrowseCoverOpened();
      rig.activateLanding();
      await rig.becomeCurrent(coverOpen: true);
      await rig.becomeCurrent();
      expect(rig.playCount, 0);
      expect(rig.coordinator.userIntentWantsPlay, isFalse);
    },
  );
}
