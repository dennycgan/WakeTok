import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/domain/source/smart_album_catalog.dart';

/// Platform-injected smart-album catalog for Build a Pool (ADR-A002).
///
/// Defaults to [IosSmartAlbumCatalog] so iOS and existing tests keep their
/// exact behaviour without overriding this provider.
final smartAlbumCatalogProvider = Provider<SmartAlbumCatalog>(
  (ref) => const IosSmartAlbumCatalog(),
);
