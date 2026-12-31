import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/presentation/presentation_media_kind.dart';
import 'package:waketok/domain/presentation/presentation_metadata.dart';
import 'package:waketok/features/main_browse/cap19_browse_toast.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_android_delete_repository.dart';
import '../../library_smoke/fake_asset_soft_delete_repository.dart';
import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_presentation_metadata_repository.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

FakeAssetSourceRepository _local([List<String> ids = const ['a1']]) {
  return FakeAssetSourceRepository(
    allIds: ids,
    availabilityById: FakeAssetSourceRepository.deviceLocalForIds(ids),
  );
}

PresentationMetadata _entry(String id, PresentationMediaKind kind) {
  return PresentationMetadata(
    assetIdentifier: id,
    mediaKind: kind,
    createdAt: DateTime.utc(2024, 1, 2, 3, 4, 5),
  );
}

FakePresentationMetadataRepository _meta({
  PresentationMediaKind kind = PresentationMediaKind.image,
  Object? basicsError,
  List<String> ids = const ['a1', 'a', 'b', 'c', 'only'],
}) {
  return FakePresentationMetadataRepository(
    basicsById: {
      for (final id in ids) id: _entry(id, kind),
    },
    basicsError: basicsError,
  );
}

ProviderContainer _containerOf(WidgetTester tester) {
  return ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
}

Future<void> _openMore(WidgetTester tester) async {
  await ensureShellMediaCoverVisible(tester);
  await tester.tap(find.byKey(const Key('cap24MoreEntryIcon')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
}

Future<void> _tapDelete(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('cap24SoftDeleteSheetDelete')));
  await tester.pumpAndSettle();
}

Future<void> _confirmDelete(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('capA5DeleteConfirmAction')));
  await tester.pumpAndSettle();
}

List<String> _queueIds(ProviderContainer container) {
  return container
      .read(browseSessionProvider)
      .requireValue
      .session
      .queue
      .orderedAssetIds;
}

Widget _androidHarness({
  required FakeAndroidDeleteRepository delete,
  FakeAssetSourceRepository? sources,
  FakePresentationMetadataRepository? metadata,
  FakeAssetSoftDeleteRepository? softDelete,
}) {
  return permissionUiHarness(
    repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
    assetSources: sources ?? _local(),
    presentationMetadata: metadata ?? _meta(),
    androidDelete: delete,
    assetSoftDelete: softDelete ?? FakeAssetSoftDeleteRepository(),
  );
}

void main() {
  tearDown(() {
    hideCap19BrowseToast();
  });

  testWidgets('A5.3 button says Delete permanently on Android', (tester) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(_androidHarness(delete: delete));
    await tester.pumpAndSettle();
    await _openMore(tester);

    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('cap24MoreHalfSheet'))),
    )!;
    expect(find.text(l10n.capA5DeletePermanently), findsOneWidget);
    expect(find.text(l10n.cap24SoftDeleteSheetDelete), findsNothing);
  });

  testWidgets('A5.3 iOS keeps Delete and skips confirm', (tester) async {
    final softDelete = FakeAssetSoftDeleteRepository();
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _local(),
        assetSoftDelete: softDelete,
      ),
    );
    await tester.pumpAndSettle();
    await _openMore(tester);

    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('cap24MoreHalfSheet'))),
    )!;
    expect(find.text(l10n.cap24SoftDeleteSheetDelete), findsOneWidget);
    await _tapDelete(tester);
    expect(find.byKey(const Key('capA5DeleteConfirmDialog')), findsNothing);
    expect(softDelete.callCount, 1);
  });

  testWidgets('A5.3 photo confirm body', (tester) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(
      _androidHarness(delete: delete, metadata: _meta()),
    );
    await tester.pumpAndSettle();
    await _openMore(tester);
    await _tapDelete(tester);

    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('capA5DeleteConfirmDialog'))),
    )!;
    expect(find.text(l10n.capA5DeleteConfirmTitle), findsOneWidget);
    expect(find.text(l10n.capA5DeleteConfirmBodyPhoto), findsOneWidget);
    await tester.tap(find.byKey(const Key('capA5DeleteConfirmCancel')));
    await tester.pumpAndSettle();
    expect(delete.callCount, 0);
  });

  testWidgets('A5.3 video confirm body', (tester) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(
      _androidHarness(
        delete: delete,
        metadata: _meta(kind: PresentationMediaKind.video),
      ),
    );
    await tester.pumpAndSettle();
    await _openMore(tester);
    await _tapDelete(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byKey(const Key('capA5DeleteConfirmDialog'))),
    )!;
    expect(find.text(l10n.capA5DeleteConfirmBodyVideo), findsOneWidget);
    await tester.tap(find.byKey(const Key('capA5DeleteConfirmCancel')));
    await tester.pumpAndSettle();
  });

  testWidgets('A5.3 Cancel / barrier / back do not delete', (tester) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(_androidHarness(delete: delete));
    await tester.pumpAndSettle();
    await _openMore(tester);

    await _tapDelete(tester);
    await tester.tap(find.byKey(const Key('capA5DeleteConfirmCancel')));
    await tester.pumpAndSettle();
    expect(delete.callCount, 0);
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
    expect(find.byKey(const Key('cap24SoftDeleteFailedToast')), findsNothing);

    await _tapDelete(tester);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(delete.callCount, 0);
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);

    await _tapDelete(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(delete.callCount, 0);
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
    expect(find.byKey(const Key('capA5DeleteConfirmDialog')), findsNothing);
  });

  testWidgets('A5.3 confirm deletes once with captured id', (tester) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(_androidHarness(delete: delete));
    await tester.pumpAndSettle();
    final container = _containerOf(tester);
    final id = container.read(mainBrowseCurrentAssetIdProvider)!;
    await _openMore(tester);
    await _tapDelete(tester);
    await _confirmDelete(tester);

    expect(delete.callCount, 1);
    expect(delete.requestedIds, [id]);
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsNothing);
    expect(_queueIds(container), isNot(contains(id)));
  });

  testWidgets('A5.3 unknown type fails without dialog or host call', (
    tester,
  ) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(
      _androidHarness(
        delete: delete,
        metadata: _meta(kind: PresentationMediaKind.unknown),
      ),
    );
    await tester.pumpAndSettle();
    await _openMore(tester);
    await _tapDelete(tester);

    expect(find.byKey(const Key('capA5DeleteConfirmDialog')), findsNothing);
    expect(delete.callCount, 0);
    expect(find.byKey(const Key('cap24SoftDeleteFailedToast')), findsOneWidget);
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
    await tester.pump(kCap19BrowseToastDuration);
    hideCap19BrowseToast();
  });

  testWidgets('A5.3 metadata error fails without dialog or host call', (
    tester,
  ) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(
      _androidHarness(
        delete: delete,
        metadata: _meta(basicsError: Exception('metadata failed')),
      ),
    );
    await tester.pumpAndSettle();
    await _openMore(tester);
    await _tapDelete(tester);

    expect(find.byKey(const Key('capA5DeleteConfirmDialog')), findsNothing);
    expect(delete.callCount, 0);
    expect(find.byKey(const Key('cap24SoftDeleteFailedToast')), findsOneWidget);
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
    await tester.pump(kCap19BrowseToastDuration);
    hideCap19BrowseToast();
  });

  testWidgets(
    'A5.3 current changes during still-in-library check: no dialog or delete',
    (tester) async {
      final delete = FakeAndroidDeleteRepository();
      final sources = _local(const ['a', 'b', 'c']);
      await tester.pumpWidget(
        _androidHarness(delete: delete, sources: sources),
      );
      await tester.pumpAndSettle();
      final container = _containerOf(tester);
      container.read(mainBrowseFeedIndexProvider.notifier).setIndex(0);
      await tester.pumpAndSettle();
      await _openMore(tester);

      final gate = Completer<void>();
      sources.beforeEachGetAssetAvailabilities = (_) => gate.future;

      await _tapDelete(tester);
      await tester.pump();
      expect(find.byKey(const Key('capA5DeleteConfirmDialog')), findsNothing);

      container.read(mainBrowseFeedIndexProvider.notifier).setIndex(2);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('capA5DeleteConfirmDialog')), findsNothing);
      expect(delete.callCount, 0);
      expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
    },
  );

  testWidgets('A5.3 host cancel keeps sheet and skips toast', (tester) async {
    final delete = FakeAndroidDeleteRepository(
      exception: FakeAndroidDeleteRepository.cancelled(),
    );
    await tester.pumpWidget(_androidHarness(delete: delete));
    await tester.pumpAndSettle();
    final before = List<String>.from(_queueIds(_containerOf(tester)));
    await _openMore(tester);
    await _tapDelete(tester);
    await _confirmDelete(tester);

    expect(delete.callCount, 1);
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
    expect(find.byKey(const Key('cap24SoftDeleteFailedToast')), findsNothing);
    expect(_queueIds(_containerOf(tester)), before);
  });

  testWidgets('A5.3 host failure keeps sheet and shows toast', (tester) async {
    final delete = FakeAndroidDeleteRepository(
      exception: FakeAndroidDeleteRepository.unknown(),
    );
    await tester.pumpWidget(_androidHarness(delete: delete));
    await tester.pumpAndSettle();
    final before = List<String>.from(_queueIds(_containerOf(tester)));
    await _openMore(tester);
    await _tapDelete(tester);
    await _confirmDelete(tester);

    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
    expect(find.byKey(const Key('cap24SoftDeleteFailedToast')), findsOneWidget);
    expect(_queueIds(_containerOf(tester)), before);
    await tester.pump(kCap19BrowseToastDuration);
    hideCap19BrowseToast();
  });

  testWidgets('A5.3 current changes mid-flight: removes captured id only', (
    tester,
  ) async {
    final gate = Completer<void>();
    final delete = FakeAndroidDeleteRepository(gate: gate);
    await tester.pumpWidget(
      _androidHarness(
        delete: delete,
        sources: _local(const ['a', 'b', 'c']),
      ),
    );
    await tester.pumpAndSettle();
    final container = _containerOf(tester);
    final before = List<String>.from(_queueIds(container));
    expect(before, hasLength(3));
    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(1);
    await tester.pumpAndSettle();
    final deleted = container.read(mainBrowseCurrentAssetIdProvider)!;
    expect(deleted, before[1]);

    await _openMore(tester);
    await _tapDelete(tester);
    await tester.tap(find.byKey(const Key('capA5DeleteConfirmAction')));
    await tester.pump();

    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(2);
    await tester.pump();
    final viewing = container.read(mainBrowseCurrentAssetIdProvider)!;
    expect(viewing, before[2]);
    expect(viewing, isNot(deleted));

    gate.complete();
    await tester.pumpAndSettle();

    expect(delete.requestedIds, [deleted]);
    final after = _queueIds(container);
    expect(after, isNot(contains(deleted)));
    expect(after, contains(viewing));
    expect(container.read(mainBrowseCurrentAssetIdProvider), viewing);
  });

  testWidgets('A5.3 success after sheet gone still removes from queue', (
    tester,
  ) async {
    final gate = Completer<void>();
    final delete = FakeAndroidDeleteRepository(gate: gate);
    await tester.pumpWidget(
      _androidHarness(
        delete: delete,
        sources: _local(const ['a', 'b', 'c']),
      ),
    );
    await tester.pumpAndSettle();
    final container = _containerOf(tester);
    final deleted = container.read(mainBrowseCurrentAssetIdProvider)!;
    await _openMore(tester);
    await _tapDelete(tester);
    await tester.tap(find.byKey(const Key('capA5DeleteConfirmAction')));
    await tester.pump();

    // Force-dismiss the sheet while the host is still in flight.
    final navigator = Navigator.of(
      tester.element(find.byKey(const Key('cap24MoreHalfSheet'))),
    );
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(delete.callCount, 1);
    expect(_queueIds(container), isNot(contains(deleted)));
  });

  testWidgets('A5.3 mid / last / only land correctly', (tester) async {
    Future<void> runCase({
      required List<String> ids,
      required int index,
    }) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final delete = FakeAndroidDeleteRepository();
      await tester.pumpWidget(
        _androidHarness(
          delete: delete,
          sources: _local(ids),
          metadata: _meta(ids: ids),
        ),
      );
      await tester.pumpAndSettle();
      final container = _containerOf(tester);
      final before = List<String>.from(_queueIds(container));
      expect(before, hasLength(ids.length));
      container.read(mainBrowseFeedIndexProvider.notifier).setIndex(index);
      await tester.pumpAndSettle();
      final deleted = container.read(mainBrowseCurrentAssetIdProvider)!;
      expect(deleted, before[index]);
      await _openMore(tester);
      await _tapDelete(tester);
      await _confirmDelete(tester);
      expect(delete.requestedIds.single, deleted);
      final after = _queueIds(container);
      expect(after, isNot(contains(deleted)));
      expect(after, hasLength(before.length - 1));
      if (after.isEmpty) {
        expect(container.read(mainBrowseCurrentAssetIdProvider), isNull);
      } else if (index >= after.length) {
        expect(
          container.read(mainBrowseCurrentAssetIdProvider),
          after.last,
        );
      } else {
        expect(
          container.read(mainBrowseCurrentAssetIdProvider),
          after[index],
        );
      }
    }

    await runCase(ids: const ['m1', 'm2', 'm3'], index: 1);
    await runCase(ids: const ['l1', 'l2', 'l3'], index: 2);
    await runCase(ids: const ['only1'], index: 0);
  });

  testWidgets('A5.3 latch blocks dismiss and double-tap while busy', (
    tester,
  ) async {
    final gate = Completer<void>();
    final delete = FakeAndroidDeleteRepository(gate: gate);
    await tester.pumpWidget(_androidHarness(delete: delete));
    await tester.pumpAndSettle();
    await _openMore(tester);
    await _tapDelete(tester);
    await tester.tap(find.byKey(const Key('capA5DeleteConfirmAction')));
    await tester.pump();
    expect(find.byKey(const Key('cap24SoftDeleteSheetDeleteBusy')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);

    await tester.tap(find.byKey(const Key('cap24SoftDeleteSheetDelete')));
    await tester.pump();
    expect(delete.callCount, 1);

    gate.complete();
    await tester.pumpAndSettle();
    expect(delete.callCount, 1);
  });

  testWidgets('A5.3 confirm action uses destructive colour', (tester) async {
    final delete = FakeAndroidDeleteRepository();
    await tester.pumpWidget(_androidHarness(delete: delete));
    await tester.pumpAndSettle();
    await _openMore(tester);
    await _tapDelete(tester);

    final tokens = waketokTheme(Brightness.dark).extension<WakeTokTokens>()!;
    final button = tester.widget<TextButton>(
      find.byKey(const Key('capA5DeleteConfirmAction')),
    );
    expect(button.style?.foregroundColor?.resolve({}), tokens.destructive);
    await tester.tap(find.byKey(const Key('capA5DeleteConfirmCancel')));
    await tester.pumpAndSettle();
  });
}
