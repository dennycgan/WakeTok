import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef VideoSurfaceBuilder = Widget Function(String assetIdentifier);

final videoSurfaceBuilderProvider = Provider<VideoSurfaceBuilder?>(
  (ref) => null,
);
final playbackSystemStopsProvider = Provider<Stream<String>>(
  (ref) => const Stream.empty(),
);
