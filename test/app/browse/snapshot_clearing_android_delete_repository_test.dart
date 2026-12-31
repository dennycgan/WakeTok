import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/snapshot_clearing_android_delete_repository.dart';

import '../../library_smoke/fake_android_delete_repository.dart';

void main() {
  test('clears snapshot cache after a successful delete', () async {
    var cleared = 0;
    final inner = FakeAndroidDeleteRepository();
    final repo = SnapshotClearingAndroidDeleteRepository(
      inner: inner,
      onDeleted: () => cleared += 1,
    );

    await repo.deleteAsset('a1');
    expect(inner.callCount, 1);
    expect(inner.requestedIds, ['a1']);
    expect(cleared, 1);
  });

  test('does not clear when delete throws', () async {
    var cleared = 0;
    final inner = FakeAndroidDeleteRepository(
      exception: FakeAndroidDeleteRepository.unknown(),
    );
    final repo = SnapshotClearingAndroidDeleteRepository(
      inner: inner,
      onDeleted: () => cleared += 1,
    );

    await expectLater(
      () => repo.deleteAsset('a1'),
      throwsA(isA<Object>()),
    );
    expect(cleared, 0);
  });
}
