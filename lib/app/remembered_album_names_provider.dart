import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Read-only listenable of remembered iOS user-album names (`albumId -> name`).
///
/// Defaults to empty (Android and tests that do not wire the iOS wrapper).
/// Overridden at the composition root on iOS.
final rememberedAlbumNamesListenableProvider =
    Provider<ValueListenable<Map<String, String>>>(
  (ref) => const _EmptyRememberedAlbumNames(),
);

/// Current remembered iOS user-album names for composition display.
final rememberedAlbumNamesProvider = Provider<Map<String, String>>((ref) {
  final listenable = ref.watch(rememberedAlbumNamesListenableProvider);
  void listener() {
    ref.invalidateSelf();
  }
  listenable.addListener(listener);
  ref.onDispose(() => listenable.removeListener(listener));
  return listenable.value;
});

class _EmptyRememberedAlbumNames
    implements ValueListenable<Map<String, String>> {
  const _EmptyRememberedAlbumNames();

  @override
  Map<String, String> get value => const <String, String>{};

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
