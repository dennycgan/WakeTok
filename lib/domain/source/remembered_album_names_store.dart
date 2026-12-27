/// Domain port for reading and writing remembered iOS user-album names.
///
/// Maps user-album source identifier -> last seen non-empty display name.
/// Used for display fallback only; remembered entries are never injected into
/// `AssetSourceRepository.listAssetSources`.
abstract class RememberedAlbumNamesStore {
  Future<Map<String, String>> loadAll();

  Future<void> saveAll(Map<String, String> entries);
}
