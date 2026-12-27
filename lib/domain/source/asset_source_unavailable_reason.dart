/// Why an Android folder source is unavailable in a Pool composition list.
///
/// iOS never sets this reason on `AssetSource`; it keeps its existing
/// "Removed from Photos" copy via default null handling.
enum AssetSourceUnavailableReason {
  /// The folder was renamed, moved, deleted, or emptied.
  notFound,

  /// The folder lives on a removable storage volume that is not mounted.
  storageUnavailable,
}
