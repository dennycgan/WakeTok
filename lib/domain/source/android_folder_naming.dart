import 'package:waketok/domain/source/android_folder_repository.dart';
import 'package:waketok/domain/source/android_system_albums.dart';

/// Structured display metadata for one Android folder, without any localised
/// text concatenation (ARB formatting happens in the UI layer).
class AndroidFolderNameFields {
  const AndroidFolderNameFields({
    required this.folderIdentifier,
    required this.displayName,
    required this.parentPathLabel,
    required this.isVolumeRoot,
    required this.onRemovableVolume,
  });

  final String folderIdentifier;

  /// Folder leaf name, or empty string when [isVolumeRoot] is true.
  final String displayName;

  /// Parent path without the leaf folder or trailing slash; null unless
  /// another folder on the same storage tier shares [displayName] (ignoring
  /// case) and this folder has a non-empty parent path.
  final String? parentPathLabel;
  final bool isVolumeRoot;
  final bool onRemovableVolume;

  @override
  bool operator ==(Object other) {
    return other is AndroidFolderNameFields &&
        other.folderIdentifier == folderIdentifier &&
        other.displayName == displayName &&
        other.parentPathLabel == parentPathLabel &&
        other.isVolumeRoot == isVolumeRoot &&
        other.onRemovableVolume == onRemovableVolume;
  }

  @override
  int get hashCode => Object.hash(
        folderIdentifier,
        displayName,
        parentPathLabel,
        isVolumeRoot,
        onRemovableVolume,
      );
}

/// Computes structured naming and same-name disambiguation fields for
/// [folders].
///
/// Rules:
/// - Folders on removable storage are marked [onRemovableVolume] = true.
/// - Files directly in a storage root (`displayName` empty or no path
///   segments) are marked [isVolumeRoot] = true with `parentPathLabel = null`.
/// - Two non-root folders collide only when their `displayName` matches
///   case-insensitively **and** their [onRemovableVolume] flag matches.
/// - Colliding folders receive their parent path (segments before the leaf,
///   joined by `/`), or null when the folder sits directly at the volume root.
Map<String, AndroidFolderNameFields> disambiguateAndroidFolders(
  List<AndroidFolder> folders,
) {
  final segmentsById = <String, List<String>>{};
  final isRootById = <String, bool>{};
  final groupCounts = <(String, bool), int>{};

  for (final folder in folders) {
    final segments = AndroidSmartAlbumCatalog.relativePathSegments(
      folder.relativePath,
    );
    final isRoot = folder.displayName.isEmpty || segments.isEmpty;
    segmentsById[folder.folderIdentifier] = segments;
    isRootById[folder.folderIdentifier] = isRoot;
    if (!isRoot) {
      final key = (folder.displayName.toLowerCase(), folder.onRemovableVolume);
      groupCounts[key] = (groupCounts[key] ?? 0) + 1;
    }
  }

  final result = <String, AndroidFolderNameFields>{};
  for (final folder in folders) {
    final id = folder.folderIdentifier;
    final isRoot = isRootById[id] ?? false;
    if (isRoot) {
      result[id] = AndroidFolderNameFields(
        folderIdentifier: id,
        displayName: '',
        parentPathLabel: null,
        isVolumeRoot: true,
        onRemovableVolume: folder.onRemovableVolume,
      );
      continue;
    }

    final key = (folder.displayName.toLowerCase(), folder.onRemovableVolume);
    final hasDuplicate = (groupCounts[key] ?? 0) > 1;
    final segments = segmentsById[id] ?? const <String>[];
    String? parentPath;
    if (hasDuplicate && segments.length > 1) {
      parentPath = segments.sublist(0, segments.length - 1).join('/');
    }

    result[id] = AndroidFolderNameFields(
      folderIdentifier: id,
      displayName: folder.displayName,
      parentPathLabel: parentPath,
      isVolumeRoot: false,
      onRemovableVolume: folder.onRemovableVolume,
    );
  }

  return result;
}
