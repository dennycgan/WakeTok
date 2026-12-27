import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_unavailable_reason.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/main_browse/smart_album_labels.dart';
import 'package:waketok/l10n/app_localizations.dart';

/// Built-in All / Photos / Videos ARB labels (never PhotoKit ids).
String builtInDisplayLabel(AppLocalizations l10n, SourceReference source) {
  if (source == SourceReference.all) {
    return l10n.libraryRowAll;
  }
  if (source == SourceReference.photos) {
    return l10n.libraryRowPhotos;
  }
  if (source == SourceReference.videos) {
    return l10n.libraryRowVideos;
  }
  return l10n.mainBrowseCompositionPeekUnknownSource;
}

/// Unified human-readable label for a catalog [AssetSource].
///
/// Formats smart-album ARB labels and Android structured location fields
/// (`parentFolderName`, `isVolumeRoot`, `onRemovableVolume`). On iOS sources
/// (all Android fields at defaults), returns the smart-album label or
/// [source.displayName], falling back to [emptyNameFallback] (or
/// [mainBrowseCompositionPeekUnknownSource] when omitted).
String assetSourceDisplayLabel(
  AppLocalizations l10n,
  AssetSource source, {
  bool includeRemovableTag = true,
  String? emptyNameFallback,
}) {
  final subtype = source.collectionSubtype;
  if (source.kind == AssetSourceKind.smartAlbum && subtype != null) {
    return smartAlbumDisplayLabel(l10n, subtype);
  }
  if (source.isVolumeRoot) {
    return source.onRemovableVolume
        ? l10n.sourceLocationSdCard
        : l10n.sourceLocationInternalStorage;
  }
  if (source.displayName.isEmpty) {
    return emptyNameFallback ?? l10n.mainBrowseCompositionPeekUnknownSource;
  }
  final parent = source.parentFolderName;
  final base = (parent != null && parent.isNotEmpty)
      ? '${source.displayName} / $parent'
      : source.displayName;
  if (source.onRemovableVolume && includeRemovableTag) {
    return '$base - ${l10n.sourceLocationSdCard}';
  }
  return base;
}

/// Human-readable composition line for Build Start freeze / peek.
///
/// Never returns a PhotoKit `localIdentifier`. Missing iOS user-album rows use
/// [rememberedAlbumNames] when available, else
/// [mainBrowseCompositionPeekUnknownAlbum]. Other missing rows keep
/// [mainBrowseCompositionPeekUnknownSource].
String compositionDisplayLabel(
  AppLocalizations l10n,
  SourceReference reference,
  List<AssetSource> catalog, {
  Map<String, String> rememberedAlbumNames = const <String, String>{},
  bool usesFolderSources = false,
}) {
  if (reference == SourceReference.all ||
      reference == SourceReference.photos ||
      reference == SourceReference.videos) {
    return builtInDisplayLabel(l10n, reference);
  }
  AssetSource? match;
  for (final source in catalog) {
    if (source.kind == reference.kind && source.id == reference.id) {
      match = source;
      break;
    }
  }
  if (match == null) {
    if (reference.kind == AssetSourceKind.album && !usesFolderSources) {
      final remembered = rememberedAlbumNames[reference.id];
      if (remembered != null && remembered.isNotEmpty) {
        return remembered;
      }
      return l10n.mainBrowseCompositionPeekUnknownAlbum;
    }
    return l10n.mainBrowseCompositionPeekUnknownSource;
  }
  return assetSourceDisplayLabel(l10n, match);
}

/// Cap 21.5 peek suffix for a parked source row (null = no suffix / P1 empty).
///
/// Matrix (owner-locked):
/// - missing + Limited → Requires Full Access
/// - missing + Full → Removed from Photos (iOS) / Not found (Android)
/// - unauthorized → Requires Full Access
/// - unavailable → storageUnavailable: SD card not available;
///   notFound: Not found; null: Removed from Photos (iOS) / Not found (Android)
/// - empty / available → none
String? compositionPeekSuffix({
  required AppLocalizations l10n,
  required PhotosAccess? access,
  required AssetSource? match,
  bool usesFolderSources = false,
}) {
  if (match == null) {
    if (access == PhotosAccess.limited) {
      return l10n.mainBrowseCompositionPeekRequiresFullAccess;
    }
    return usesFolderSources
        ? l10n.sourceUnavailableNotFound
        : l10n.mainBrowseCompositionPeekRemovedFromPhotos;
  }
  switch (match.availability) {
    case AssetSourceAvailability.unauthorized:
      return l10n.mainBrowseCompositionPeekRequiresFullAccess;
    case AssetSourceAvailability.unavailable:
      return switch (match.unavailableReason) {
        AssetSourceUnavailableReason.storageUnavailable =>
          l10n.sourceUnavailableSdCard,
        AssetSourceUnavailableReason.notFound =>
          l10n.sourceUnavailableNotFound,
        null => usesFolderSources
            ? l10n.sourceUnavailableNotFound
            : l10n.mainBrowseCompositionPeekRemovedFromPhotos,
      };
    case AssetSourceAvailability.empty:
    case AssetSourceAvailability.available:
      return null;
  }
}

String compositionPeekLine({
  required AppLocalizations l10n,
  required PhotosAccess? access,
  required SourceReference reference,
  required List<AssetSource> catalog,
  String? frozenLabel,
  Map<String, String> rememberedAlbumNames = const <String, String>{},
  bool usesFolderSources = false,
}) {
  AssetSource? match;
  for (final source in catalog) {
    if (source.kind == reference.kind && source.id == reference.id) {
      match = source;
      break;
    }
  }
  final unavailableReason = match?.unavailableReason;
  final String name;
  if (match != null && unavailableReason != null) {
    name = assetSourceDisplayLabel(
      l10n,
      match,
      includeRemovableTag:
          unavailableReason != AssetSourceUnavailableReason.storageUnavailable,
    );
  } else {
    final live = compositionDisplayLabel(
      l10n,
      reference,
      catalog,
      rememberedAlbumNames: rememberedAlbumNames,
      usesFolderSources: usesFolderSources,
    );
    name = (frozenLabel != null && frozenLabel.isNotEmpty)
        ? frozenLabel
        : live;
  }
  final suffix = compositionPeekSuffix(
    l10n: l10n,
    access: access,
    match: match,
    usesFolderSources: usesFolderSources,
  );
  if (suffix == null) {
    return name;
  }
  return '$name ($suffix)';
}
