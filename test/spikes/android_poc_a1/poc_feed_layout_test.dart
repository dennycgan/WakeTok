import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/spikes/android_poc_a1/android_poc_a1_apis.g.dart';
import 'package:waketok/spikes/android_poc_a1/poc_feed_page.dart';
import 'package:waketok/spikes/android_poc_a1/poc_session.dart';
import 'package:waketok/spikes/android_poc_a1/poc_stats.dart';

class _FakePort implements PocPlaybackPort {
  int nextTextureId = 1;

  @override
  Future<int> bindAndPlay({
    required int requestId,
    required PocMediaItemDto item,
    required String storage,
  }) async {
    final int textureId = nextTextureId;
    nextTextureId += 1;
    return textureId;
  }

  @override
  Future<void> stopPlayback() async {}
}

Future<Uint8List> _portraitPng({required int width, required int height}) async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFFFF0000),
  );
  final ui.Image image = await recorder.endRecording().toImage(width, height);
  final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('low-resolution portrait photo touches at least one page edge', (
    WidgetTester tester,
  ) async {
    const Size page = Size(300, 600);
    late final Uint8List png;
    await tester.runAsync(() async {
      png = await _portraitPng(width: 20, height: 50);
    });
    final PocFeedSession session = PocFeedSession(
      port: _FakePort(),
      stats: PocStatsBook(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: page.width,
            height: page.height,
            child: PocFeedItemView(
              item: PocMediaItemDto(
                volume: 'external_primary',
                mediaId: 1,
                isVideo: false,
              ),
              thumb: png,
              isCurrent: true,
              session: session,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();

    final Size imageSize = tester.getSize(find.byType(Image));
    expect(imageSize, page);
    session.dispose();
  });

  testWidgets('low-resolution portrait video touches at least one page edge', (
    WidgetTester tester,
  ) async {
    const Size page = Size(300, 600);
    final PocFeedSession session = PocFeedSession(
      port: _FakePort(),
      stats: PocStatsBook(),
    );
    session.coverVisible = false;
    session.textureId = 1;
    session.geometry = const PocVideoGeometry(
      width: 20,
      height: 50,
      rotationDegrees: 0,
      pixelWidthHeightRatio: 1,
      applyRotation: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: page.width,
            height: page.height,
            child: PocFeedItemView(
              item: PocMediaItemDto(
                volume: 'external_primary',
                mediaId: 2,
                isVideo: true,
              ),
              thumb: null,
              isCurrent: true,
              session: session,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final Size fitted = tester.getSize(find.byType(FittedBox).first);
    expect(fitted, page);
    final Rect content = tester.getRect(find.byKey(const Key('poc-video-display')));
    expect(
      content.width == page.width || content.height == page.height,
      isTrue,
    );
    session.dispose();
  });

  testWidgets('before the first frame only the cover is shown', (
    WidgetTester tester,
  ) async {
    late final Uint8List png;
    await tester.runAsync(() async {
      png = await _portraitPng(width: 20, height: 50);
    });
    final PocFeedSession session = PocFeedSession(
      port: _FakePort(),
      stats: PocStatsBook(),
    );
    session.textureId = 7;
    session.geometry = const PocVideoGeometry(
      width: 20,
      height: 50,
      rotationDegrees: 0,
      pixelWidthHeightRatio: 1,
      applyRotation: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PocFeedItemView(
            item: PocMediaItemDto(
              volume: 'external_primary',
              mediaId: 3,
              isVideo: true,
            ),
            thumb: png,
            isCurrent: true,
            session: session,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(Texture), findsNothing);
    session.dispose();
  });

  testWidgets('after the first frame the cover stays under the texture', (
    WidgetTester tester,
  ) async {
    late final Uint8List png;
    await tester.runAsync(() async {
      png = await _portraitPng(width: 20, height: 50);
    });
    final PocFeedSession session = PocFeedSession(
      port: _FakePort(),
      stats: PocStatsBook(),
    );
    session.coverVisible = false;
    session.textureId = 7;
    session.geometry = const PocVideoGeometry(
      width: 20,
      height: 50,
      rotationDegrees: 0,
      pixelWidthHeightRatio: 1,
      applyRotation: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PocFeedItemView(
            item: PocMediaItemDto(
              volume: 'external_primary',
              mediaId: 4,
              isVideo: true,
            ),
            thumb: png,
            isCurrent: true,
            session: session,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(Texture), findsOneWidget);
    final List<Widget> stackChildren =
        tester
            .widget<Stack>(
              find.descendant(
                of: find.byType(PocFeedItemView),
                matching: find.byType(Stack),
              ),
            )
            .children;
    expect(stackChildren[1], isA<Image>());
    expect(stackChildren[2], isA<PocVideoSurface>());
    session.dispose();
  });

  testWidgets('the next video uses a new texture id', (
    WidgetTester tester,
  ) async {
    final _FakePort port = _FakePort();
    final PocFeedSession session = PocFeedSession(
      port: port,
      stats: PocStatsBook(),
    );
    await session.becomeCurrent(
      item: PocMediaItemDto(
        volume: 'external_primary',
        mediaId: 5,
        isVideo: true,
      ),
      storage: 'internal',
    );
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pump();
    final int firstTextureId = session.textureId!;
    session.coverVisible = false;
    session.geometry = const PocVideoGeometry(
      width: 20,
      height: 50,
      rotationDegrees: 0,
      pixelWidthHeightRatio: 1,
      applyRotation: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PocFeedItemView(
            item: PocMediaItemDto(
              volume: 'external_primary',
              mediaId: 5,
              isVideo: true,
            ),
            thumb: null,
            isCurrent: true,
            session: session,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<Texture>(find.byType(Texture)).textureId,
      firstTextureId,
    );

    await session.becomeCurrent(
      item: PocMediaItemDto(
        volume: 'external_primary',
        mediaId: 6,
        isVideo: true,
      ),
      storage: 'internal',
    );
    await tester.pump(const Duration(milliseconds: 90));
    await tester.pump();
    final int secondTextureId = session.textureId!;
    expect(secondTextureId, isNot(firstTextureId));
    session.coverVisible = false;
    session.geometry = const PocVideoGeometry(
      width: 20,
      height: 50,
      rotationDegrees: 0,
      pixelWidthHeightRatio: 1,
      applyRotation: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PocFeedItemView(
            item: PocMediaItemDto(
              volume: 'external_primary',
              mediaId: 6,
              isVideo: true,
            ),
            thumb: null,
            isCurrent: true,
            session: session,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<Texture>(find.byType(Texture)).textureId,
      secondTextureId,
    );
    session.dispose();
  });
}
