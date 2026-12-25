import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/core/gestures/delayed_release_scroll_behavior.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/main.dart';

import '../../features/authorization/permission_ui_test_harness.dart';

Future<double> _swipe(
  WidgetTester tester, {
  required bool enabled,
  required int pauseMs,
  bool reverse = false,
}) async {
  final controller = PageController(initialPage: 2);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      scrollBehavior: enabled ? const DelayedReleaseScrollBehavior() : null,
      home: PageView.builder(
        controller: controller,
        scrollDirection: Axis.vertical,
        physics: const AlwaysScrollableScrollPhysics(),
        allowImplicitScrolling: true,
        itemCount: 5,
        itemBuilder: (_, _) => const SizedBox.expand(),
      ),
    ),
  );
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(PageView)),
  );
  var time = Duration.zero;
  const step = Duration(milliseconds: 10);
  for (final dy in [
    -30,
    -30,
    -30,
    if (reverse) ...[30, 30, 30, 30],
  ]) {
    await tester.pump(step);
    time += step;
    await gesture.moveBy(Offset(0, dy.toDouble()), timeStamp: time);
  }
  final pause = Duration(milliseconds: pauseMs);
  await tester.pump(pause);
  expect((controller.page! - 2).abs(), inExclusiveRange(0, 0.5));
  await gesture.up(timeStamp: time + pause);
  await tester.pumpAndSettle();
  return controller.page!;
}

void main() {
  for (final enabled in [false, true]) {
    final mode = enabled ? 'enabled' : 'default';
    testWidgets('WakeTokApp selects the $mode scroll behaviour', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            photosAuthorizationRepositoryProvider.overrideWithValue(
              ControllablePhotosAuthorizationRepository(
                PhotosAccess.notDetermined,
              ),
            ),
            if (enabled)
              platformCapabilitiesProvider.overrideWithValue(
                PlatformCapabilities.android,
              ),
          ],
          child: const WakeTokApp(),
        ),
      );
      await tester.pumpAndSettle();
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(
        app.scrollBehavior,
        enabled ? isA<DelayedReleaseScrollBehavior>() : isNull,
      );
    });

    testWidgets('ordinary ListView, $mode, release after 90 ms', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: enabled ? const DelayedReleaseScrollBehavior() : null,
          home: ListView.builder(
            controller: controller,
            itemExtent: 80,
            itemCount: 100,
            itemBuilder: (_, _) => const SizedBox.expand(),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      for (final ms in [10, 20, 30]) {
        await tester.pump(const Duration(milliseconds: 10));
        await gesture.moveBy(
          const Offset(0, -30),
          timeStamp: Duration(milliseconds: ms),
        );
      }
      await tester.pump(const Duration(milliseconds: 90));
      final atRelease = controller.offset;
      expect(atRelease, greaterThan(0));
      await gesture.up(timeStamp: const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(
        controller.offset,
        enabled ? greaterThan(atRelease) : equals(atRelease),
      );
    });

    for (final pause in [0, 40, 41, 60, 90, 150, 151, 200]) {
      testWidgets('vertical PageView, $mode, release after $pause ms', (
        tester,
      ) async {
        final page = await _swipe(tester, enabled: enabled, pauseMs: pause);
        final advances = enabled ? pause <= 150 : pause <= 40;
        expect(page, advances ? 3 : 2);
      });
    }
  }

  testWidgets('a late release follows the final drag direction', (
    tester,
  ) async {
    final page = await _swipe(
      tester,
      enabled: true,
      pauseMs: 90,
      reverse: true,
    );
    expect(page, 1);
  });

  testWidgets('one move is insufficient for a velocity estimate', (
    tester,
  ) async {
    final tracker = DelayedReleaseVelocityTracker(PointerDeviceKind.touch)
      ..addPosition(Duration.zero, Offset.zero)
      ..addPosition(const Duration(milliseconds: 10), const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 90));
    expect(tracker.getVelocity(), Velocity.zero);
  });

  testWidgets('a break between moves still discards older motion', (
    tester,
  ) async {
    final tracker = DelayedReleaseVelocityTracker(PointerDeviceKind.touch)
      ..addPosition(Duration.zero, Offset.zero)
      ..addPosition(const Duration(milliseconds: 10), const Offset(0, -40))
      ..addPosition(const Duration(milliseconds: 20), const Offset(0, -80))
      ..addPosition(const Duration(milliseconds: 80), const Offset(0, -82));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tracker.getVelocity(), Velocity.zero);
  });

  testWidgets(
    'long drags keep the latest Flutter fit and expire after a hold',
    (tester) async {
      final tracker = DelayedReleaseVelocityTracker(PointerDeviceKind.touch);
      final reference = VelocityTracker.withKind(PointerDeviceKind.touch);
      for (var i = 0; i < 32; i++) {
        final time = Duration(milliseconds: i * 3);
        final point = Offset(i * 1.5, i < 12 ? i * 4.0 : 48 - (i - 12) * 3.0);
        tracker.addPosition(time, point);
        reference.addPosition(time, point);
      }
      final expected = reference.getVelocityEstimate()!;
      expect(
        tracker.getVelocityEstimate()!.pixelsPerSecond,
        expected.pixelsPerSecond,
      );
      await tester.pump(const Duration(milliseconds: 90));
      final replay = tracker.getVelocityEstimate()!;
      expect(replay.pixelsPerSecond, expected.pixelsPerSecond);
      expect(replay.offset, expected.offset);
      expect(replay.duration, expected.duration);
      await tester.pump(const Duration(milliseconds: 61));
      expect(tracker.getVelocity(), Velocity.zero);
    },
  );
}
