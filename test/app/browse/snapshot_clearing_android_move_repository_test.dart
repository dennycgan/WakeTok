import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/snapshot_clearing_android_move_repository.dart';
import 'package:waketok/domain/library/android_move_repository.dart';

import '../../library_smoke/fake_android_move_repository.dart';

void main() {
  test('clears snapshot only after a successful move', () async {
    var clears = 0;
    final inner = FakeAndroidMoveRepository(
      folderIdentifiers: const ['dest'],
      moveResult: const AndroidMoveResult(assetIdentifier: 'a1'),
    );
    final repo = SnapshotClearingAndroidMoveRepository(
      inner: inner,
      onMoved: () => clears += 1,
    );

    await repo.listMoveTargets('a1');
    expect(clears, 0);

    await repo.moveAsset('a1', 'dest');
    expect(clears, 1);
  });

  test('does not clear when move throws', () async {
    var clears = 0;
    final inner = FakeAndroidMoveRepository(
      moveException: FakeAndroidMoveRepository.unknown(),
    );
    final repo = SnapshotClearingAndroidMoveRepository(
      inner: inner,
      onMoved: () => clears += 1,
    );

    await expectLater(
      repo.moveAsset('a1', 'dest'),
      throwsA(isA<Object>()),
    );
    expect(clears, 0);
  });
}
