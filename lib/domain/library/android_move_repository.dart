/// Folders the host allows as move targets for one Android media item.
///
/// [folderIdentifiers] order is meaningless; Dart decides names and ranking
/// from [AssetSourceRepository.listAssetSources].
class AndroidMoveTargets {
  const AndroidMoveTargets({
    this.currentFolderIdentifier,
    required this.folderIdentifiers,
  });

  /// `volume:bucket_id` of the item's current folder, or null when unknown.
  final String? currentFolderIdentifier;

  /// Folders that can accept a same-storage move of this item.
  final List<String> folderIdentifiers;
}

/// Successful same-storage move result.
class AndroidMoveResult {
  const AndroidMoveResult({
    required this.assetIdentifier,
    this.newDisplayName,
  });

  /// Identifier of the file in the target folder after the move.
  final String assetIdentifier;

  /// Display name with extension when the host renamed the file; null when
  /// the name is unchanged.
  final String? newDisplayName;
}

/// Android-only move surface (Cap A5.2). Bound only when the host can move.
///
/// Default provider is `null` (iOS Add to Album). Errors are thrown as
/// [PlatformException] with [AppError] codes unchanged from the host.
abstract class AndroidMoveRepository {
  Future<AndroidMoveTargets> listMoveTargets(String assetIdentifier);

  Future<AndroidMoveResult> moveAsset(
    String assetIdentifier,
    String folderIdentifier,
  );
}
