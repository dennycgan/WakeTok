/// Persisted metadata for an Android folder source so Saved Pools can still
/// show the folder's name and location after the folder disappears or its
/// removable storage is unmounted.
class RememberedSourceName {
  const RememberedSourceName({
    required this.sourceId,
    required this.displayName,
    required this.parentPathLabel,
    required this.isVolumeRoot,
    required this.volumeName,
    required this.onRemovableVolume,
  });

  final String sourceId;
  final String displayName;
  final String? parentPathLabel;
  final bool isVolumeRoot;
  final String volumeName;
  final bool onRemovableVolume;

  @override
  bool operator ==(Object other) {
    return other is RememberedSourceName &&
        other.sourceId == sourceId &&
        other.displayName == displayName &&
        other.parentPathLabel == parentPathLabel &&
        other.isVolumeRoot == isVolumeRoot &&
        other.volumeName == volumeName &&
        other.onRemovableVolume == onRemovableVolume;
  }

  @override
  int get hashCode => Object.hash(
        sourceId,
        displayName,
        parentPathLabel,
        isVolumeRoot,
        volumeName,
        onRemovableVolume,
      );
}

/// Domain port for reading and writing remembered Android folder names.
///
/// Pruning and refresh policies live in the app layer.
abstract class RememberedSourceNamesStore {
  Future<Map<String, RememberedSourceName>> loadAll();

  Future<void> saveAll(Map<String, RememberedSourceName> entries);
}
