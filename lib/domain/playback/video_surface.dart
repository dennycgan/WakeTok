/// A texture and its upright display geometry, reported by the playback host.
class VideoSurface {
  const VideoSurface({
    required this.assetIdentifier,
    required this.textureId,
    required this.width,
    required this.height,
    required this.pixelWidthHeightRatio,
    required this.rotationDegrees,
  });

  final String assetIdentifier;
  final int textureId;
  final int width;
  final int height;
  final double pixelWidthHeightRatio;
  final int rotationDegrees;
}

typedef VideoMagnification = ({
  double scale,
  double translationX,
  double translationY,
});
