import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';

/// Filters [sources] to albums that may appear in the Move to Album panel.
///
/// Keeps [sources] order. Includes [AndroidMoveTargets.currentFolderIdentifier]
/// even when it is absent from [folderIdentifiers]. Drops volume roots and
/// unavailable (gone) rows. Does not consult [AssetSource.canAddContent].
List<AssetSource> filterMoveTargetAlbums({
  required List<AssetSource> sources,
  required List<String> folderIdentifiers,
  String? currentFolderIdentifier,
}) {
  final wanted = <String>{...folderIdentifiers};
  final current = currentFolderIdentifier;
  if (current != null && current.isNotEmpty) {
    wanted.add(current);
  }
  if (wanted.isEmpty) {
    return const <AssetSource>[];
  }

  final result = <AssetSource>[];
  for (final source in sources) {
    if (!wanted.contains(source.id)) {
      continue;
    }
    if (source.isVolumeRoot) {
      continue;
    }
    if (source.availability == AssetSourceAvailability.unavailable) {
      continue;
    }
    result.add(source);
  }
  return result;
}

/// Whether the filtered list has any destination other than [currentFolderId].
bool hasMoveDestinationOtherThanCurrent({
  required List<AssetSource> albums,
  String? currentFolderId,
}) {
  for (final album in albums) {
    if (album.id != currentFolderId) {
      return true;
    }
  }
  return false;
}
