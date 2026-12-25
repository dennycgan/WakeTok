import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:waketok/domain/playback/video_surface.dart';
import 'package:waketok/features/main_browse/magnification_surface.dart';

class AndroidVideoSurface extends StatelessWidget {
  const AndroidVideoSurface({
    super.key,
    required this.assetIdentifier,
    required this.surface,
    required this.magnification,
  });

  final String assetIdentifier;
  final ValueListenable<VideoSurface?> surface;
  final ValueListenable<VideoMagnification> magnification;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoSurface?>(
      valueListenable: surface,
      builder: (context, frame, _) {
        if (frame == null ||
            frame.assetIdentifier != assetIdentifier ||
            frame.width <= 0 ||
            frame.height <= 0 ||
            !frame.pixelWidthHeightRatio.isFinite ||
            frame.pixelWidthHeightRatio <= 0) {
          return const SizedBox.expand();
        }
        return ValueListenableBuilder<VideoMagnification>(
          valueListenable: magnification,
          child: Center(
            child: AspectRatio(
              aspectRatio:
                  frame.width * frame.pixelWidthHeightRatio / frame.height,
              child: RotatedBox(
                quarterTurns: frame.rotationDegrees ~/ 90,
                child: Texture(textureId: frame.textureId),
              ),
            ),
          ),
          builder: (context, value, child) => Transform(
            alignment: Alignment.center,
            transform: MagnificationMatrix(
              scale: value.scale,
              translation: Offset(value.translationX, value.translationY),
            ).matrix,
            child: child,
          ),
        );
      },
    );
  }
}
