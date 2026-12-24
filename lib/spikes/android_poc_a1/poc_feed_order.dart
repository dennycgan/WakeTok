import 'dart:math';

import 'package:waketok/spikes/android_poc_a1/android_poc_a1_apis.g.dart';

/// Shuffle photos and videos separately, then emit two videos and one photo.
List<PocMediaItemDto> buildPocFeedOrder(
  List<PocMediaItemDto> items, {
  Random? random,
}) {
  final Random rng = random ?? Random();
  final List<PocMediaItemDto> photos =
      items.where((PocMediaItemDto item) => !item.isVideo).toList()
        ..shuffle(rng);
  final List<PocMediaItemDto> videos =
      items.where((PocMediaItemDto item) => item.isVideo).toList()..shuffle(rng);
  final List<PocMediaItemDto> ordered = <PocMediaItemDto>[];
  int photoIndex = 0;
  int videoIndex = 0;
  while (photoIndex < photos.length || videoIndex < videos.length) {
    for (int i = 0; i < 2 && videoIndex < videos.length; i++) {
      ordered.add(videos[videoIndex]);
      videoIndex += 1;
    }
    if (photoIndex < photos.length) {
      ordered.add(photos[photoIndex]);
      photoIndex += 1;
    }
  }
  return ordered;
}
