/// Android-only permanent delete surface (Cap A5.3).
///
/// Bound only when the host can permanently delete. Default provider is `null`
/// (iOS Cap 24 soft-delete). Errors are thrown as [PlatformException] with
/// [AppError] codes unchanged from the host.
abstract class AndroidDeleteRepository {
  Future<void> deleteAsset(String assetIdentifier);
}
