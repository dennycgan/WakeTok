import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/features/main_browse/scrubber_policy.dart';
import 'package:waketok/features/main_browse/video_progress_scrubber.dart';
import 'package:waketok/l10n/app_localizations.dart';

import 'cap18_5_preview_jpeg.dart';

/// A3.4b: release keeps the rested second when lifting only jitters the finger.

List<ScrubPaintedSecond> _history(List<(double, int, double)> entries) => [
  for (final (seconds, firstPaintedMs, lastFingerX) in entries)
    ScrubPaintedSecond(
      seconds: seconds,
      firstPaintedMs: firstPaintedMs,
      lastFingerX: lastFingerX,
    ),
];

ScrubLiftDecision _decide(
  List<(double, int, double)> entries, {
  required int releaseMs,
  required double? releaseFingerX,
}) {
  return scrubberLiftJitterCommit(
    history: _history(entries),
    releaseMs: releaseMs,
    releaseFingerX: releaseFingerX,
    currentRuleSeconds: entries.isEmpty ? -1 : entries.last.$1,
  );
}

Widget _harness({
  required Stream<PlaybackRuntimeEvent> runtimeEvents,
  required void Function(double) onComplete,
  required bool ignoresScrubLiftJitter,
  required int Function() clockMs,
}) {
  return MaterialApp(
    theme: waketokTheme(Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Stack(
        children: [
          VideoProgressScrubber(
            assetIdentifier: 'v1',
            frozen: false,
            runtimeEvents: runtimeEvents,
            onScrubComplete: onComplete,
            requestPreview: (seconds) async => ScrubPreviewFrame(
              jpegBytes: kCap185TestPreviewJpeg,
              actualSeconds: seconds,
            ),
            ignoresScrubLiftJitter: ignoresScrubLiftJitter,
            clockMs: clockMs,
          ),
        ],
      ),
    ),
  );
}

Offset _deltaForSeekChange({
  required double seekDeltaSeconds,
  required double durationSeconds,
  required double hitWidth,
}) {
  final inner = scrubberTrackInnerWidth(hitWidth);
  return Offset(seekDeltaSeconds / durationSeconds * inner, 0);
}

const _duration = 9087.0;
const _restSec = 2996.0;
const _jitterSec = 3006.0;

class _ScrubberRig {
  _ScrubberRig(this.tester);

  final WidgetTester tester;
  final runtime = StreamController<PlaybackRuntimeEvent>();
  final completed = <double>[];
  final logs = <String>[];
  int now = 0;

  /// Captures logs for [body]; debugPrint must be restored before the test ends.
  Future<void> run({
    required bool capability,
    required Future<void> Function() body,
  }) async {
    addTearDown(runtime.close);
    final previous = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) {
        logs.add(message);
      }
    };
    try {
      await _pump(capability: capability);
      await body();
    } finally {
      debugPrint = previous;
    }
  }

  Future<void> _pump({required bool capability}) async {
    await tester.pumpWidget(
      _harness(
        runtimeEvents: runtime.stream,
        onComplete: completed.add,
        ignoresScrubLiftJitter: capability,
        clockMs: () => now,
      ),
    );
    await tester.pump();
    runtime.add(
      const PlaybackRuntimeEvent(
        planId: 'p',
        currentItemIdentifier: 'v1',
        currentIndex: 0,
        playbackPositionSeconds: _restSec,
        playbackState: PlaybackRuntimeState.paused,
        durationSeconds: _duration,
      ),
    );
    await tester.pump();
  }

  Finder get scrubber => find.byKey(const Key('mainBrowseVideoScrubber'));

  Offset jitter() => _deltaForSeekChange(
    seekDeltaSeconds: _jitterSec - _restSec,
    durationSeconds: _duration,
    hitWidth: tester.getSize(scrubber).width,
  );

  /// Rest on [_restSec], let a 10 s jitter paint, then lift 20 ms later.
  Future<void> restJitterLift({required int startMs}) async {
    now = startMs;
    final gesture = await tester.startGesture(tester.getCenter(scrubber));
    await tester.pump(); // paints the rest at startMs
    now = startMs + 1000;
    await gesture.moveBy(jitter());
    await tester.pump(); // paints the jitter second
    now = startMs + 1020;
    await gesture.up();
    await tester.pump();
  }

  List<String> get liftLines =>
      logs.where((line) => line.contains('liftJitter')).toList();
}

void main() {
  group('scrubberLiftJitterCommit', () {
    test('Device-B 3802 -> 3812: 17 ms, 0.5 px keeps the rest', () {
      final decision = _decide(
        [(3802, 0, 100), (3812, 1000, 100.5)],
        releaseMs: 1017,
        releaseFingerX: 100.5,
      );
      expect(decision.commitSeconds, 3802);
      expect(decision.usedRest, isTrue);
      expect(decision.restSeconds, 3802);
      expect(decision.sinceRestMs, 17);
      expect(decision.movedPx, 0.5);
    });

    test('Device-B 4742 -> 4762: 23 ms, 1.0 px keeps the rest', () {
      final decision = _decide(
        [(4742, 0, 200), (4752, 1000, 200.5), (4762, 1010, 201)],
        releaseMs: 1023,
        releaseFingerX: 201,
      );
      expect(decision.commitSeconds, 4742);
      expect(decision.sinceRestMs, 23);
      expect(decision.movedPx, 1.0);
    });

    test('Device-B 5699 -> 5709: 42 ms, 0.5 px keeps the rest', () {
      final decision = _decide(
        [(5699, 0, 50), (5709, 1000, 50.5)],
        releaseMs: 1042,
        releaseFingerX: 50.5,
      );
      expect(decision.commitSeconds, 5699);
      expect(decision.sinceRestMs, 42);
    });

    test('Device-B 3094 -> 3124: jitter across seconds, 34 ms, 1.5 px', () {
      final decision = _decide(
        [
          (3094, 0, 10),
          (3104, 1000, 10.5),
          (3114, 1010, 11),
          (3124, 1020, 11.5),
        ],
        releaseMs: 1034,
        releaseFingerX: 11.5,
      );
      expect(decision.commitSeconds, 3094);
      expect(decision.sinceRestMs, 34);
      expect(decision.movedPx, 1.5);
    });

    test('Device-A 571 -> 573: 17 ms, 0.5 px keeps the rest', () {
      final decision = _decide(
        [(571, 0, 80), (573, 1000, 80.5)],
        releaseMs: 1017,
        releaseFingerX: 80.5,
      );
      expect(decision.commitSeconds, 571);
    });

    test('Device-B 12446 -> 12556: 15 ms, 3.05 px keeps the rest', () {
      final decision = _decide(
        [
          (12446, 0, 304.51),
          (12464, 1000, 305),
          (12483, 1005, 305.52),
          (12556, 1010, 307.56),
        ],
        releaseMs: 1015,
        releaseFingerX: 307.56,
      );
      expect(decision.commitSeconds, 12446);
      expect(decision.usedRest, isTrue);
      expect(decision.sinceRestMs, 15);
      expect(decision.movedPx, closeTo(3.05, 1e-9));
    });

    test('moving more than 6 px away does not go back', () {
      final decision = _decide(
        [(3802, 0, 100), (3812, 1000, 102), (3830, 1050, 107)],
        releaseMs: 1100,
        releaseFingerX: 107,
      );
      expect(decision.commitSeconds, 3830);
      expect(decision.usedRest, isFalse);
      expect(decision.restSeconds, 3802);
      expect(decision.movedPx, 7);
    });

    test(
      'leaving the rest more than 150 ms before release does not go back',
      () {
        final decision = _decide(
          [
            (3802, 0, 100),
            (3812, 1000, 100.5),
            (3822, 1100, 101),
            (3832, 1200, 101.5),
          ],
          releaseMs: 1260,
          releaseFingerX: 101.5,
        );
        expect(decision.commitSeconds, 3832);
        expect(decision.usedRest, isFalse);
        expect(decision.sinceRestMs, 260);
      },
    );

    test('the limits themselves still count as jitter', () {
      // The jitter second must itself stay under the rest time, or rule 1 wins.
      final decision = _decide(
        [(3802, 0, 100), (3812, 1000, 101), (3822, 1100, 103)],
        releaseMs: 1000 + kScrubLiftMaxSinceRestMs,
        releaseFingerX: 100 + kScrubLiftMaxMovePx,
      );
      expect(decision.commitSeconds, 3802);
      final shortRest = _decide(
        [(3802, 0, 100), (3812, kScrubRestMinShownMs - 1, 100.5)],
        releaseMs: kScrubRestMinShownMs + 10,
        releaseFingerX: 100.5,
      );
      expect(shortRest.commitSeconds, 3812);
      expect(shortRest.restSeconds, isNull);
    });

    test('slow step-by-step adjustment keeps the last step', () {
      final decision = _decide(
        [(100, 0, 20), (101, 300, 20.2), (102, 600, 20.4)],
        releaseMs: 900,
        releaseFingerX: 20.4,
      );
      expect(decision.commitSeconds, 102);
      expect(decision.usedRest, isTrue);
      expect(decision.sinceRestMs, 0);
    });

    test('a fast drag that never rests keeps the current rule', () {
      final entries = [
        for (var i = 0; i <= 10; i++) (i * 20.0, i * 16, i * 2.0),
      ];
      final decision = _decide(
        entries,
        releaseMs: 10 * 16 + 16,
        releaseFingerX: 20,
      );
      expect(decision.commitSeconds, 200);
      expect(decision.usedRest, isFalse);
      expect(decision.restSeconds, isNull);
    });

    test('back-and-forth jitter keeps the rest', () {
      final onNeighbour = _decide(
        [
          (3802, 0, 100),
          (3812, 1000, 100.5),
          (3802, 1010, 100),
          (3812, 1020, 100.5),
        ],
        releaseMs: 1030,
        releaseFingerX: 100.5,
      );
      expect(onNeighbour.commitSeconds, 3802);
      expect(onNeighbour.sinceRestMs, 30);
      final backOnRest = _decide(
        [(3802, 0, 100), (3812, 1000, 100.5), (3802, 1010, 100)],
        releaseMs: 1030,
        releaseFingerX: 100,
      );
      expect(backOnRest.commitSeconds, 3802);
    });

    test('start and end of the video', () {
      final start = _decide(
        [(0, 0, 5), (2, 1000, 5.5)],
        releaseMs: 1017,
        releaseFingerX: 5.5,
      );
      expect(start.commitSeconds, 0);
      final end = _decide(
        [(7800, 0, 380), (7790, 1000, 379.5)],
        releaseMs: 1017,
        releaseFingerX: 379.5,
      );
      expect(end.commitSeconds, 7800);
    });

    test('no painted second or no finger keeps the current rule', () {
      final empty = scrubberLiftJitterCommit(
        history: const [],
        releaseMs: 100,
        releaseFingerX: 10,
        currentRuleSeconds: 42,
      );
      expect(empty.commitSeconds, 42);
      expect(empty.usedRest, isFalse);
      final noFinger = _decide(
        [(3802, 0, 100), (3812, 1000, 100.5)],
        releaseMs: 1017,
        releaseFingerX: null,
      );
      expect(noFinger.commitSeconds, 3812);
      expect(noFinger.usedRest, isFalse);
    });
  });

  group('scrubberRecordPaintedSecond', () {
    List<ScrubPaintedSecond> record(
      List<ScrubPaintedSecond> history,
      double seconds,
      int nowMs,
      double fingerX,
    ) => scrubberRecordPaintedSecond(
      history: history,
      seconds: seconds,
      nowMs: nowMs,
      fingerX: fingerX,
    );

    test('the same second keeps its first paint and updates the finger', () {
      var history = record(const [], 10, 0, 100);
      history = record(history, 10, 200, 100.4);
      expect(history, hasLength(1));
      expect(history.single.firstPaintedMs, 0);
      expect(history.single.lastFingerX, 100.4);
    });

    test('entries before the most recent rest are dropped', () {
      var history = record(const [], 10, 0, 100);
      history = record(history, 11, 300, 101);
      history = record(history, 12, 310, 102);
      // 11 showed only 10 ms, so 10 is still the most recent rest.
      expect(history.map((e) => e.seconds), [10, 11, 12]);
      history = record(history, 13, 600, 103);
      // 12 showed 290 ms: it is now the most recent rest.
      expect(history.map((e) => e.seconds), [12, 13]);
      history = record(history, 14, 610, 104);
      expect(history.map((e) => e.seconds), [12, 13, 14]);
    });

    test('without any rest the whole drag is kept', () {
      var history = const <ScrubPaintedSecond>[];
      for (var i = 0; i < 5; i++) {
        history = record(history, i.toDouble(), i * 16, i * 2.0);
      }
      expect(history, hasLength(5));
    });
  });

  test('only Android turns the capability on', () {
    expect(PlatformCapabilities.android.ignoresScrubLiftJitter, isTrue);
    expect(PlatformCapabilities.ios.ignoresScrubLiftJitter, isFalse);
  });

  testWidgets('capability on: a painted lift jitter commits the rest', (
    tester,
  ) async {
    final rig = _ScrubberRig(tester);
    await rig.run(capability: true, body: () => rig.restJitterLift(startMs: 0));

    expect(rig.completed, [_restSec]);
    expect(rig.liftLines, hasLength(1));
    expect(rig.liftLines.single, contains('restSec=2996'));
    expect(rig.liftLines.single, contains('restLeftMs=20'));
    expect(rig.liftLines.single, contains('restUsed=true'));
  });

  testWidgets('capability off: the painted jitter second is committed', (
    tester,
  ) async {
    final rig = _ScrubberRig(tester);
    await rig.run(
      capability: false,
      body: () => rig.restJitterLift(startMs: 0),
    );

    expect(rig.completed, [_jitterSec]);
    expect(rig.liftLines, hasLength(1));
    expect(rig.liftLines.single, isNot(contains('restSec=')));
  });

  testWidgets('a new drag does not use the previous drag records', (
    tester,
  ) async {
    final rig = _ScrubberRig(tester);
    await rig.run(
      capability: true,
      body: () async {
        rig.now = 0;
        final first = await tester.startGesture(tester.getCenter(rig.scrubber));
        await tester.pump();
        // A sub-second nudge commits the drag without changing the second.
        await first.moveBy(const Offset(0.01, 0));
        await tester.pump();
        rig.now = 1000;
        await first.up();
        await tester.pump();
        expect(rig.completed, [_restSec]);

        // Same second again, but this drag's own rest lasts only 10 ms.
        rig.now = 1010;
        final second = await tester.startGesture(
          tester.getCenter(rig.scrubber),
        );
        await tester.pump();
        rig.now = 1020;
        await second.moveBy(rig.jitter());
        await tester.pump();
        rig.now = 1030;
        await second.up();
        await tester.pump();
      },
    );

    expect(rig.completed, [_restSec, _jitterSec]);
    expect(rig.liftLines.last, contains('restUsed=false'));
  });
}
