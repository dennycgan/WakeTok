import 'package:waketok/domain/library/android_delete_repository.dart';

/// Composition-root wrapper: after a successful permanent delete, clear the
/// whole Browse Snapshot cache. Feature code keeps calling
/// [AndroidDeleteRepository] only.
class SnapshotClearingAndroidDeleteRepository
    implements AndroidDeleteRepository {
  SnapshotClearingAndroidDeleteRepository({
    required AndroidDeleteRepository inner,
    required void Function() onDeleted,
  })  : _inner = inner,
        _onDeleted = onDeleted;

  final AndroidDeleteRepository _inner;
  final void Function() _onDeleted;

  @override
  Future<void> deleteAsset(String assetIdentifier) async {
    await _inner.deleteAsset(assetIdentifier);
    _onDeleted();
  }
}
