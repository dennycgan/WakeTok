import 'dart:typed_data';

/// Cover candidate returned by the Android folder data source.
///
/// [rank] is zero-based in the shared library order (0 = newest).
class AndroidCover {
  const AndroidCover({
    required this.assetIdentifier,
    required this.rank,
  });

  final String assetIdentifier;
  final int rank;

  @override
  bool operator ==(Object other) {
    return other is AndroidCover &&
        other.assetIdentifier == assetIdentifier &&
        other.rank == rank;
  }

  @override
  int get hashCode => Object.hash(assetIdentifier, rank);
}

/// One non-empty media folder on an Android external storage volume.
class AndroidFolder {
  const AndroidFolder({
    required this.folderIdentifier,
    required this.volumeName,
    required this.onRemovableVolume,
    required this.displayName,
    required this.relativePath,
    required this.itemCount,
    required this.cover,
  });

  /// Stable identifier formatted as `volume:bucket_id` (ADR-A005).
  final String folderIdentifier;
  final String volumeName;
  final bool onRemovableVolume;

  /// Empty string for items stored directly in a storage volume root.
  final String displayName;

  /// Relative path reported by MediaStore, with a trailing slash (empty for
  /// a storage volume root).
  final String relativePath;
  final int itemCount;
  final AndroidCover cover;

  @override
  bool operator ==(Object other) {
    return other is AndroidFolder &&
        other.folderIdentifier == folderIdentifier &&
        other.volumeName == volumeName &&
        other.onRemovableVolume == onRemovableVolume &&
        other.displayName == displayName &&
        other.relativePath == relativePath &&
        other.itemCount == itemCount &&
        other.cover == cover;
  }

  @override
  int get hashCode => Object.hash(
        folderIdentifier,
        volumeName,
        onRemovableVolume,
        displayName,
        relativePath,
        itemCount,
        cover,
      );
}

/// Dart-owned predicate for matching extra videos inside one exact folder.
class AndroidVideoMatch {
  const AndroidVideoMatch({
    required this.relativePath,
    required this.fileNamePattern,
  });

  final String relativePath;
  final String fileNamePattern;

  @override
  bool operator ==(Object other) {
    return other is AndroidVideoMatch &&
        other.relativePath == relativePath &&
        other.fileNamePattern == fileNamePattern;
  }

  @override
  int get hashCode => Object.hash(relativePath, fileNamePattern);
}

/// Snapshot of Android folders, library totals and matched-video summary.
class AndroidFolderCatalog {
  const AndroidFolderCatalog({
    required this.libraryState,
    required this.photoCount,
    required this.videoCount,
    required this.volumeNames,
    required this.folders,
    required this.newestVideo,
    required this.matchedVideoCount,
    required this.newestMatchedVideo,
  });

  final String libraryState;
  final int photoCount;
  final int videoCount;
  final List<String> volumeNames;
  final List<AndroidFolder> folders;
  final AndroidCover? newestVideo;
  final int matchedVideoCount;
  final AndroidCover? newestMatchedVideo;
}

/// Domain port for Android-only asynchronous folder operations (ADR-A002).
abstract class AndroidFolderRepository {
  Future<AndroidFolderCatalog> listFolders({AndroidVideoMatch? videoMatch});

  Future<List<String>> resolveFolders(
    List<String> folderIdentifiers, {
    AndroidVideoMatch? videoMatch,
  });

  Future<Uint8List?> requestCover(
    String assetIdentifier, {
    required int targetSizePx,
  });

  Future<String> libraryState();
}
