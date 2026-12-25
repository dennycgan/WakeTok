import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/android_video_surface.dart';
import 'package:waketok/domain/playback/video_surface.dart';
import 'package:waketok/features/main_browse/magnification_surface.dart';

void main() {
  testWidgets(
    'upright texture fits the page and turns inside its display rectangle',
    (tester) async {
      final surface = ValueNotifier<VideoSurface?>(null);
      final magnification = ValueNotifier<VideoMagnification>((
        scale: 1,
        translationX: 0,
        translationY: 0,
      ));
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 300,
            height: 400,
            child: AndroidVideoSurface(
              assetIdentifier: 'a',
              surface: surface,
              magnification: magnification,
            ),
          ),
        ),
      );
      final texture = find.byType(Texture);
      expect(texture, findsNothing);
      for (final (width, height, ratio, degrees, fitted) in [
        (100, 200, 1.0, 0, const Size(200, 400)),
        (300, 100, 1.0, 90, const Size(300, 100)),
        (100, 100, 1.5, 270, const Size(300, 200)),
      ]) {
        surface.value = VideoSurface(
          assetIdentifier: 'a',
          textureId: 5,
          width: width,
          height: height,
          pixelWidthHeightRatio: ratio,
          rotationDegrees: degrees,
        );
        await tester.pump();
        expect(tester.getSize(find.byType(AspectRatio)), fitted);
        expect(
          tester.getCenter(find.byType(AspectRatio)),
          tester.getCenter(find.byType(AndroidVideoSurface)),
        );
        expect(
          tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns,
          degrees ~/ 90,
        );
        expect(tester.getSize(texture), degrees == 0 ? fitted : fitted.flipped);
      }
      magnification.value = (scale: 2, translationX: 7, translationY: -9);
      await tester.pump();
      final transform = tester.widget<Transform>(find.byType(Transform));
      expect(transform.alignment, Alignment.center);
      expect(
        transform.transform,
        const MagnificationMatrix(scale: 2, translation: Offset(7, -9)).matrix,
      );
      surface.value = const VideoSurface(
        assetIdentifier: 'b',
        textureId: 8,
        width: 1,
        height: 1,
        pixelWidthHeightRatio: 1,
        rotationDegrees: 0,
      );
      await tester.pump();
      expect(texture, findsNothing);
    },
  );
}
