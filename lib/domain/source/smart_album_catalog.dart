import 'package:waketok/domain/source/smart_album_boundary.dart';

/// Platform-injectable policy controlling which smart-album subtypes appear in
/// Build a Pool and how they are ordered.
abstract class SmartAlbumCatalog {
  /// Returns true when [subtype] is enabled for the Build a Pool smart-album
  /// section.
  bool isAllowedSubtype(int subtype);

  /// Sorts visible smart-album items in product display order.
  List<T> sortForDisplay<T>(
    List<T> items, {
    required int Function(T item) subtypeOf,
  });
}

/// Default iOS smart-album catalog delegating unchanged to
/// [SmartAlbumBoundary].
class IosSmartAlbumCatalog implements SmartAlbumCatalog {
  const IosSmartAlbumCatalog();

  @override
  bool isAllowedSubtype(int subtype) =>
      SmartAlbumBoundary.isWhitelisted(subtype);

  @override
  List<T> sortForDisplay<T>(
    List<T> items, {
    required int Function(T item) subtypeOf,
  }) {
    return SmartAlbumBoundary.sortForDisplay(items, subtypeOf: subtypeOf);
  }
}
