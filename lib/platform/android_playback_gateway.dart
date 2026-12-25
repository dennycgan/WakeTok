import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:waketok/domain/playback/video_surface.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart'
    as pigeon;
import 'package:waketok/platform/playback_gateway.dart';

class AndroidPlaybackGateway extends PlaybackGateway
    implements pigeon.AndroidPlaybackFlutterApi {
  AndroidPlaybackGateway({super.api}) {
    pigeon.AndroidPlaybackFlutterApi.setUp(this);
  }

  final _surface = ValueNotifier<VideoSurface?>(null);
  final _magnification = ValueNotifier<VideoMagnification>((
    scale: 1,
    translationX: 0,
    translationY: 0,
  ));
  final _systemStops = StreamController<String>.broadcast();

  ValueListenable<VideoSurface?> get surface => _surface;
  ValueListenable<VideoMagnification> get magnification => _magnification;
  Stream<String> get systemStops => _systemStops.stream;

  @override
  void onVideoSurfaceChanged(pigeon.AndroidVideoSurfaceDto? surface) {
    _surface.value = surface == null
        ? null
        : VideoSurface(
            assetIdentifier: surface.assetIdentifier,
            textureId: surface.textureId,
            width: surface.width,
            height: surface.height,
            pixelWidthHeightRatio: surface.pixelWidthHeightRatio,
            rotationDegrees: surface.rotationDegrees,
          );
  }

  @override
  void onPlaybackStoppedBySystem(String assetIdentifier) {
    _systemStops.add(assetIdentifier);
  }

  @override
  Future<void> setDisplayMagnification({
    required double scale,
    required double translationX,
    required double translationY,
  }) async {
    _magnification.value = (
      scale: scale,
      translationX: translationX,
      translationY: translationY,
    );
  }

  @override
  void dispose() {
    pigeon.AndroidPlaybackFlutterApi.setUp(null);
    _surface.dispose();
    _magnification.dispose();
    _systemStops.close();
    super.dispose();
  }
}
