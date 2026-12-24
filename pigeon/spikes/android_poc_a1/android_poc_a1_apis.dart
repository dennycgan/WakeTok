/// Cap A1 PoC contract. Dart and Kotlin only. Not the production Pigeon source.
library;

import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/spikes/android_poc_a1/android_poc_a1_apis.g.dart',
    kotlinOut:
        'android/app/src/main/kotlin/com/dennycgan/waketok/generated/AndroidPocA1Apis.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.dennycgan.waketok.generated'),
    dartPackageName: 'waketok',
  ),
)

class PocMediaItemDto {
  PocMediaItemDto({
    required this.volume,
    required this.mediaId,
    required this.isVideo,
  });

  String volume;
  int mediaId;
  bool isVideo;
}

class PocStorageCountsDto {
  PocStorageCountsDto({
    required this.internalPhotos,
    required this.internalVideos,
    required this.sdPhotos,
    required this.sdVideos,
    required this.hasSdCard,
  });

  int internalPhotos;
  int internalVideos;
  int sdPhotos;
  int sdVideos;
  bool hasSdCard;
}

@HostApi()
abstract class AndroidPocA1Api {
  bool hasReadPermission();

  @async
  bool requestReadPermission();

  @async
  PocStorageCountsDto queryCounts();

  /// [storage] is `internal` or `sd`. Order is not defined.
  @async
  List<PocMediaItemDto> listMedia(String storage);

  /// JPEG bytes for a system thumbnail, longest edge at most 512.
  @async
  Uint8List? loadThumbnail(String volume, int mediaId, bool isVideo);

  /// Cancels an in-flight thumbnail load for this item, if any.
  void cancelThumbnail(String volume, int mediaId, bool isVideo);

  int ensureTexture();

  /// Creates a new texture, binds the player, and returns the new texture id.
  int bindAndPlay(int requestId, String volume, int mediaId, String storage);

  void stopPlayback();
}

@FlutterApi()
abstract class AndroidPocA1FlutterApi {
  void onFirstFrame(int requestId, int firstFrameMs);

  void onPlaybackError(int requestId, String code);

  void onVideoGeometry(
    int requestId,
    int width,
    int height,
    int rotationDegrees,
    double pixelWidthHeightRatio,
    bool applyRotation,
  );
}
