import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/spikes/android_poc_a1/android_poc_a1_apis.g.dart';
import 'package:waketok/spikes/android_poc_a1/poc_session.dart';
import 'package:waketok/spikes/android_poc_a1/poc_stats.dart';

class _FakePort implements PocPlaybackPort {
  final List<int> binds = <int>[];
  int stops = 0;
  Completer<void>? holdStop;

  @override
  Future<int> bindAndPlay({
    required int requestId,
    required PocMediaItemDto item,
    required String storage,
  }) async {
    binds.add(requestId);
    return binds.length;
  }

  @override
  Future<void> stopPlayback() async {
    stops += 1;
    final Completer<void>? hold = holdStop;
    if (hold != null) {
      await hold.future;
    }
  }
}

PocMediaItemDto _video(int id) {
  return PocMediaItemDto(volume: 'external_primary', mediaId: id, isVideo: true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('late first frame does not uncover the new page', () async {
    final _FakePort port = _FakePort();
    final PocStatsBook stats = PocStatsBook();
    final PocFeedSession session = PocFeedSession(port: port, stats: stats);
    await session.becomeCurrent(item: _video(1), storage: 'internal');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(port.binds, isNotEmpty);
    final int firstRequest = port.binds.first;
    await session.becomeCurrent(item: _video(2), storage: 'internal');
    session.onFirstFrame(firstRequest, 40);
    expect(session.coverVisible, isTrue);
    session.dispose();
  });

  test('leaving during dwell does not bind the player', () async {
    final _FakePort port = _FakePort();
    final PocFeedSession session = PocFeedSession(
      port: port,
      stats: PocStatsBook(),
    );
    await session.becomeCurrent(item: _video(1), storage: 'internal');
    await session.leaveCurrent();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(port.binds, isEmpty);
    expect(statsAttempts(session), 0);
    session.dispose();
  });

  test('leaving before first frame is a cancel; after first frame stays success',
      () async {
    final _FakePort port = _FakePort();
    final PocStatsBook stats = PocStatsBook();
    final PocFeedSession session = PocFeedSession(port: port, stats: stats);

    await session.becomeCurrent(item: _video(1), storage: 'internal');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    await session.leaveCurrent();
    expect(stats.internal.first.cancels, 1);
    expect(stats.internal.first.successes, 0);

    await session.becomeCurrent(item: _video(1), storage: 'internal');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    session.onFirstFrame(port.binds.last, 30);
    await session.leaveCurrent();
    expect(stats.internal.repeat.successes, 1);
    expect(stats.internal.repeat.cancels, 0);
    session.dispose();
  });

  test('two first-frame events for one attempt count once', () async {
    final _FakePort port = _FakePort();
    final PocStatsBook stats = PocStatsBook();
    final PocFeedSession session = PocFeedSession(port: port, stats: stats);
    await session.becomeCurrent(item: _video(3), storage: 'sd');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    session.onFirstFrame(port.binds.single, 20);
    session.onFirstFrame(port.binds.single, 21);
    expect(stats.sd.first.successes, 1);
    expect(stats.sd.first.attempts, 1);
    session.dispose();
  });

  test('leaving while stop is outstanding does not bind', () async {
    final _FakePort port = _FakePort();
    final PocFeedSession session = PocFeedSession(
      port: port,
      stats: PocStatsBook(),
    );
    await session.becomeCurrent(item: _video(1), storage: 'internal');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(port.binds, hasLength(1));
    port.holdStop = Completer<void>();
    final Future<void> switching =
        session.becomeCurrent(item: _video(2), storage: 'internal');
    await session.leaveCurrent();
    port.holdStop!.complete();
    await switching;
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(port.binds, hasLength(1));
    session.dispose();
  });

  test('summary equation holds with an in-flight attempt', () async {
    final _FakePort port = _FakePort();
    final PocStatsBook stats = PocStatsBook();
    final PocFeedSession session = PocFeedSession(port: port, stats: stats);
    await session.becomeCurrent(item: _video(4), storage: 'internal');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(stats.internal.first.equationHolds, isTrue);
    expect(stats.internal.first.inFlight, 1);
    session.onPlaybackError(port.binds.single, 'unsupported_video');
    expect(stats.internal.first.errors, 1);
    expect(stats.internal.first.equationHolds, isTrue);
    session.dispose();
  });
}

int statsAttempts(PocFeedSession session) {
  return session.stats.internal.first.attempts +
      session.stats.internal.repeat.attempts;
}
