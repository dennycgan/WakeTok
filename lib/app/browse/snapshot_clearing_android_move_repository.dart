import 'package:waketok/domain/library/android_move_repository.dart';

/// Composition-root wrapper: after a successful move, clear the whole Browse
/// Snapshot cache. Feature code keeps calling [AndroidMoveRepository] only.
class SnapshotClearingAndroidMoveRepository implements AndroidMoveRepository {
  SnapshotClearingAndroidMoveRepository({
    required AndroidMoveRepository inner,
    required void Function() onMoved,
  })  : _inner = inner,
        _onMoved = onMoved;

  final AndroidMoveRepository _inner;
  final void Function() _onMoved;

  @override
  Future<AndroidMoveTargets> listMoveTargets(String assetIdentifier) =>
      _inner.listMoveTargets(assetIdentifier);

  @override
  Future<AndroidMoveResult> moveAsset(
    String assetIdentifier,
    String folderIdentifier,
  ) async {
    final result = await _inner.moveAsset(assetIdentifier, folderIdentifier);
    _onMoved();
    return result;
  }
}
