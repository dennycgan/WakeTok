import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/library/android_move_repository.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/presentation/presentation_media_kind.dart';
import 'package:waketok/domain/presentation/presentation_metadata.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/features/main_browse/cap19_browse_toast.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';

import '../../library_smoke/fake_album_mutation_repository.dart';
import '../../library_smoke/fake_android_move_repository.dart';
import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_presentation_metadata_repository.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

AssetSource _folder({
  required String id,
  required String displayName,
  String? parentFolderName,
  bool isVolumeRoot = false,
  bool unavailable = false,
  bool shownAsSystemAlbum = false,
  bool onRemovableVolume = false,
}) {
  return AssetSource(
    kind: AssetSourceKind.album,
    id: id,
    displayName: displayName,
    estimatedCount: 2,
    availability: unavailable
        ? AssetSourceAvailability.unavailable
        : AssetSourceAvailability.available,
    canAddContent: false,
    parentFolderName: parentFolderName,
    isVolumeRoot: isVolumeRoot,
    shownAsSystemAlbum: shownAsSystemAlbum,
    onRemovableVolume: onRemovableVolume,
  );
}

Future<void> _openMoveSheet(WidgetTester tester) async {
  await ensureShellMediaCoverVisible(tester);
  await tester.tap(find.byKey(const Key('cap19EntryIcon')));
  await tester.pumpAndSettle();
}

Future<void> _settleToasts(WidgetTester tester) async {
  await tester.pump(kCap19BrowseToastDuration);
  resetCap19BrowseToastForTest();
}

ProviderContainer _containerOf(WidgetTester tester) {
  return ProviderScope.containerOf(
    tester.element(find.byKey(const Key('cap19MoveToAlbumHalfSheet'))),
  );
}

Widget _harness({
  required FakeAndroidMoveRepository move,
  FakeAssetSourceRepository? sources,
  FakePresentationMetadataRepository? metadata,
  FakeAlbumMutationRepository? albumMutations,
  List<AssetSource>? folders,
}) {
  final assetSources = sources ??
      FakeAssetSourceRepository(
        allIds: const ['a1'],
        availabilityById:
            FakeAssetSourceRepository.deviceLocalForIds(const ['a1']),
        extraSources: folders ??
            [
              _folder(id: 'cur', displayName: 'Camera'),
              _folder(id: 'trips', displayName: 'Trips'),
              _folder(
                id: 'shots',
                displayName: 'Screenshots',
                shownAsSystemAlbum: true,
              ),
              _folder(
                id: 'trips-sd',
                displayName: 'Trips',
                parentFolderName: 'Pictures',
                onRemovableVolume: true,
              ),
              _folder(id: 'root', displayName: '', isVolumeRoot: true),
              _folder(id: 'gone', displayName: 'Gone', unavailable: true),
            ],
      );
  return permissionUiHarness(
    repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
    assetSources: assetSources,
    androidMove: move,
    presentationMetadata: metadata ?? FakePresentationMetadataRepository(),
    albumMutations: albumMutations,
  );
}

void main() {
  tearDown(resetCap19BrowseToastForTest);

  testWidgets('null provider keeps Add to Album chrome and drag-dismiss',
      (tester) async {
    final mutations = FakeAlbumMutationRepository();
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: FakeAssetSourceRepository(
          allIds: const ['a1'],
          availabilityById:
              FakeAssetSourceRepository.deviceLocalForIds(const ['a1']),
          extraSources: [
            AssetSource(
              kind: AssetSourceKind.album,
              id: 'album-a',
              displayName: 'Alpha',
              estimatedCount: 1,
              availability: AssetSourceAvailability.available,
              canAddContent: true,
            ),
          ],
        ),
        albumMutations: mutations,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    expect(find.byKey(const Key('cap19ActionsHalfSheet')), findsOneWidget);
    expect(find.text('Add to Album'), findsWidgets);
    expect(find.byKey(const Key('cap19FavoritesRow')), findsOneWidget);
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsNothing);

    await tester.drag(
      find.byKey(const Key('cap19ActionsHalfSheet')),
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19ActionsHalfSheet')), findsNothing);
  });

  testWidgets('move panel filters order, current badge, screenshots, labels',
      (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['shots', 'trips', 'trips-sd', 'root', 'gone'],
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);
    expect(find.text('Move to Album'), findsOneWidget);
    expect(find.byKey(const Key('cap19FavoritesRow')), findsNothing);
    expect(find.byKey(const Key('cap19MoveAlbumPickerRow-cur')), findsOneWidget);
    expect(
      find.byKey(const Key('cap19MoveAlbumCurrentBadge-cur')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('cap19MoveAlbumPickerRow-shots')), findsOneWidget);
    expect(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')), findsOneWidget);
    expect(
      find.byKey(const Key('cap19MoveAlbumPickerRow-trips-sd')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('cap19MoveAlbumPickerRow-root')), findsNothing);
    expect(find.byKey(const Key('cap19MoveAlbumPickerRow-gone')), findsNothing);
    expect(find.text('Trips / Pictures - SD card'), findsOneWidget);
    expect(
      find.byKey(const Key('cap19MoveAlbumPickerFooter')),
      findsOneWidget,
    );

    // listAssetSources order: cur, trips, shots, trips-sd (roots/gone dropped).
    final curTop =
        tester.getTopLeft(find.byKey(const Key('cap19MoveAlbumPickerRow-cur'))).dy;
    final tripsTop = tester
        .getTopLeft(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')))
        .dy;
    final shotsTop = tester
        .getTopLeft(find.byKey(const Key('cap19MoveAlbumPickerRow-shots')))
        .dy;
    expect(curTop, lessThan(tripsTop));
    expect(tripsTop, lessThan(shotsTop));
  });

  testWidgets('only current folder shows empty copy without list or footer',
      (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur'],
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    expect(find.byKey(const Key('cap19MoveAlbumPickerEmpty')), findsOneWidget);
    expect(
      find.text('No other album can hold this photo.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('cap19MoveAlbumPickerList')), findsNothing);
    expect(find.byKey(const Key('cap19MoveAlbumPickerFooter')), findsNothing);
  });

  testWidgets('video empty copy uses video wording', (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur'],
    );
    final metadata = FakePresentationMetadataRepository(
      basicsById: {
        'a1': const PresentationMetadata(
          assetIdentifier: 'a1',
          mediaKind: PresentationMediaKind.video,
        ),
      },
    );
    await tester.pumpWidget(_harness(move: move, metadata: metadata));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    expect(
      find.text('No other album can hold this video.'),
      findsOneWidget,
    );
  });

  testWidgets('footer copy differs for photo and video', (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);
    expect(
      find.text('Only albums that can hold this photo are shown.'),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    final videoMeta = FakePresentationMetadataRepository(
      basicsById: {
        'a1': const PresentationMetadata(
          assetIdentifier: 'a1',
          mediaKind: PresentationMediaKind.video,
        ),
      },
    );
    await tester.pumpWidget(_harness(move: move, metadata: videoMeta));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);
    expect(
      find.text('Only albums that can hold this video are shown.'),
      findsOneWidget,
    );
  });

  testWidgets('list host failure shows Retry and does not crash', (tester) async {
    final move = FakeAndroidMoveRepository(
      listException: PlatformException(code: 'unknown', message: 'stub'),
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    expect(find.byKey(const Key('cap19MoveAlbumPickerListError')), findsOneWidget);
    expect(find.byKey(const Key('cap19MoveAlbumPickerRetry')), findsOneWidget);

    move.listException = null;
    move.currentFolderIdentifier = 'cur';
    move.folderIdentifiers = const ['cur', 'trips'];
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRetry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveAlbumPickerList')), findsOneWidget);
  });

  testWidgets(
    'metadata error and unknown kind show list error; Retry reloads',
    (tester) async {
      final move = FakeAndroidMoveRepository(
        currentFolderIdentifier: 'cur',
        folderIdentifiers: const ['cur', 'trips'],
      );
      final metadata = FakePresentationMetadataRepository(
        basicsError: Exception('metadata failed'),
      );
      await tester.pumpWidget(_harness(move: move, metadata: metadata));
      await tester.pumpAndSettle();
      await _openMoveSheet(tester);
      expect(
        find.byKey(const Key('cap19MoveAlbumPickerListError')),
        findsOneWidget,
      );
      metadata.basicsError = null;
      await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRetry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cap19MoveAlbumPickerList')), findsOneWidget);

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      final unknownMeta = FakePresentationMetadataRepository(
        basicsById: {
          'a1': const PresentationMetadata(
            assetIdentifier: 'a1',
            mediaKind: PresentationMediaKind.unknown,
          ),
        },
      );
      await tester.pumpWidget(_harness(move: move, metadata: unknownMeta));
      await tester.pumpAndSettle();
      await _openMoveSheet(tester);
      expect(
        find.byKey(const Key('cap19MoveAlbumPickerListError')),
        findsOneWidget,
      );
      unknownMeta.basicsById['a1'] = const PresentationMetadata(
        assetIdentifier: 'a1',
        mediaKind: PresentationMediaKind.image,
      );
      await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRetry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cap19MoveAlbumPickerList')), findsOneWidget);
    },
  );

  testWidgets('success closes panel and shows toast; cancel keeps panel',
      (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('capA5MoveSuccessToast')), findsOneWidget);
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsNothing);
    expect(move.moveCalls, 1);
    await _settleToasts(tester);

    move.moveException = FakeAndroidMoveRepository.cancelled();
    await _openMoveSheet(tester);
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);
    expect(find.byKey(const Key('capA5MoveErrorToast')), findsNothing);
    expect(find.byKey(const Key('capA5MoveSuccessToast')), findsNothing);
  });

  testWidgets('renamed success and failure toasts', (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
      moveResult: const AndroidMoveResult(
        assetIdentifier: 'a1',
        newDisplayName: 'IMG_1 (1).jpg',
      ),
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('capA5MoveSuccessRenamedToast')), findsOneWidget);
    expect(find.textContaining('IMG_1 (1).jpg'), findsOneWidget);
    await _settleToasts(tester);

    move.moveResult = null;
    move.moveException = FakeAndroidMoveRepository.unknown();
    await _openMoveSheet(tester);
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('capA5MoveErrorToast')), findsOneWidget);
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);
    await _settleToasts(tester);
  });

  testWidgets('busy blocks barrier and second tap; double-tap moves once',
      (tester) async {
    final gate = Completer<void>();
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips', 'shots'],
      moveGate: gate,
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pump();
    expect(move.moveCalls, 1);

    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-shots')));
    await tester.pump();
    expect(move.moveCalls, 1);

    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsNothing);
    await _settleToasts(tester);
  });

  testWidgets(
    'two taps without pump: only first moves; no failure toast',
    (tester) async {
      final gate = Completer<void>();
      final move = FakeAndroidMoveRepository(
        currentFolderIdentifier: 'cur',
        folderIdentifiers: const ['cur', 'trips', 'shots'],
        moveGate: gate,
      );
      await tester.pumpWidget(_harness(move: move));
      await tester.pumpAndSettle();
      await _openMoveSheet(tester);

      await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
      await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-shots')));
      await tester.pump();

      expect(move.moveCalls, 1);
      expect(move.moveHistory.single.folderId, 'trips');
      expect(find.byKey(const Key('capA5MoveErrorToast')), findsNothing);
      expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(move.moveCalls, 1);
      expect(find.byKey(const Key('capA5MoveErrorToast')), findsNothing);
      await _settleToasts(tester);
    },
  );

  testWidgets('availability check pending blocks dismiss and system back',
      (tester) async {
    final sources = FakeAssetSourceRepository(
      allIds: const ['a1'],
      availabilityById:
          FakeAssetSourceRepository.deviceLocalForIds(const ['a1']),
      extraSources: [
        _folder(id: 'cur', displayName: 'Camera'),
        _folder(id: 'trips', displayName: 'Trips'),
      ],
    );
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move, sources: sources));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    final gate = Completer<void>();
    sources.beforeEachGetAssetAvailabilities = (_) => gate.future;

    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pump();
    expect(move.moveCalls, 0);

    await tester.tapAt(const Offset(5, 5));
    await tester.pump();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(move.moveCalls, 1);
    await _settleToasts(tester);
  });

  testWidgets('system back blocked while move in flight; idle back closes',
      (tester) async {
    final gate = Completer<void>();
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
      moveGate: gate,
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsNothing);
    await _settleToasts(tester);

    await _openMoveSheet(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsNothing);
  });

  testWidgets('missing asset shows unavailable dialog; move not called',
      (tester) async {
    final sources = FakeAssetSourceRepository(
      allIds: const ['a1'],
      availabilityById:
          FakeAssetSourceRepository.deviceLocalForIds(const ['a1']),
      extraSources: [
        _folder(id: 'cur', displayName: 'Camera'),
        _folder(id: 'trips', displayName: 'Trips'),
      ],
    );
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move, sources: sources));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    sources.availabilityById['a1'] = AssetAvailability.unavailable;
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();

    expect(move.moveCalls, 0);
    expect(
      find.byKey(const Key('stillInLibraryUnavailableDialog')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const Key('stillInLibraryUnavailableDialogDismiss')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);

    sources.availabilityById['a1'] = AssetAvailability.deviceLocal;
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();
    expect(move.moveCalls, 1);
    await _settleToasts(tester);
  });

  testWidgets('availability probe error shows move error; move not called',
      (tester) async {
    final sources = FakeAssetSourceRepository(
      allIds: const ['a1'],
      availabilityById:
          FakeAssetSourceRepository.deviceLocalForIds(const ['a1']),
      extraSources: [
        _folder(id: 'cur', displayName: 'Camera'),
        _folder(id: 'trips', displayName: 'Trips'),
      ],
    );
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move, sources: sources));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    sources.getAssetAvailabilitiesException = Exception('probe failed');
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();

    expect(move.moveCalls, 0);
    expect(find.byKey(const Key('capA5MoveErrorToast')), findsOneWidget);
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);
    await _settleToasts(tester);
  });

  testWidgets('tapping current folder does not move', (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-cur')));
    await tester.pumpAndSettle();
    expect(move.moveCalls, 0);
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);
  });

  testWidgets('success leaves queue, feed index and roundEpoch unchanged',
      (tester) async {
    final sources = FakeAssetSourceRepository(
      allIds: const ['a1', 'a2', 'a3'],
      availabilityById: FakeAssetSourceRepository.deviceLocalForIds(
        const ['a1', 'a2', 'a3'],
      ),
      extraSources: [
        _folder(id: 'cur', displayName: 'Camera'),
        _folder(id: 'trips', displayName: 'Trips'),
      ],
    );
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move, sources: sources));
    await tester.pumpAndSettle();

    final shell = tester.element(find.byType(MaterialApp));
    final container = ProviderScope.containerOf(shell);
    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(1);
    await tester.pumpAndSettle();

    final beforeIds = List<String>.from(
      container.read(browseSessionProvider).requireValue.session.queue.orderedAssetIds,
    );
    final beforeIndex = container.read(mainBrowseFeedIndexProvider);
    final beforeEpoch =
        container.read(browseSessionProvider).requireValue.roundEpoch;
    expect(beforeIds, hasLength(3));
    expect(beforeIndex, 1);

    await _openMoveSheet(tester);
    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();
    expect(move.moveCalls, 1);

    expect(
      container.read(browseSessionProvider).requireValue.session.queue.orderedAssetIds,
      beforeIds,
    );
    expect(container.read(mainBrowseFeedIndexProvider), beforeIndex);
    expect(
      container.read(browseSessionProvider).requireValue.roundEpoch,
      beforeEpoch,
    );
    await _settleToasts(tester);
  });

  testWidgets('entry and Cap24 button semantics use Move to Album when injected',
      (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await ensureShellMediaCoverVisible(tester);

    expect(
      tester.getSemantics(find.byKey(const Key('cap19EntryIcon'))).label,
      'Move to Album',
    );

    await tester.tap(find.byKey(const Key('cap24MoreEntryIcon')));
    await tester.pumpAndSettle();
    expect(find.text('Move to Album'), findsWidgets);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
  });

  testWidgets('null provider keeps Cap19 entry semantics as Add to album',
      (tester) async {
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: FakeAssetSourceRepository(
          allIds: const ['a1'],
          availabilityById:
              FakeAssetSourceRepository.deviceLocalForIds(const ['a1']),
          extraSources: [
            AssetSource(
              kind: AssetSourceKind.album,
              id: 'album-a',
              displayName: 'Alpha',
              estimatedCount: 1,
              availability: AssetSourceAvailability.available,
              canAddContent: true,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await ensureShellMediaCoverVisible(tester);
    expect(
      tester.getSemantics(find.byKey(const Key('cap19EntryIcon'))).label,
      'Add to album actions',
    );

    await tester.tap(find.byKey(const Key('cap24MoreEntryIcon')));
    await tester.pumpAndSettle();
    expect(find.text('Add to Album'), findsWidgets);
  });

  testWidgets('locked id is used even when current asset changes',
      (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    final sources = FakeAssetSourceRepository(
      allIds: const ['a1', 'a2'],
      availabilityById:
          FakeAssetSourceRepository.deviceLocalForIds(const ['a1', 'a2']),
      extraSources: [
        _folder(id: 'cur', displayName: 'Camera'),
        _folder(id: 'trips', displayName: 'Trips'),
      ],
    );
    await tester.pumpWidget(_harness(move: move, sources: sources));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    final container = _containerOf(tester);
    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(1);
    await tester.pump();
    expect(container.read(mainBrowseCurrentAssetIdProvider), 'a2');

    await tester.tap(find.byKey(const Key('cap19MoveAlbumPickerRow-trips')));
    await tester.pumpAndSettle();
    expect(move.moveHistory, isNotEmpty);
    expect(move.moveHistory.single.assetId, 'a1');
    expect(move.listRequestedIds, everyElement('a1'));
    await _settleToasts(tester);
  });

  testWidgets('stale list result from a previous open is discarded',
      (tester) async {
    final gate = Completer<void>();
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur'],
      listGate: gate,
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await ensureShellMediaCoverVisible(tester);
    await tester.tap(find.byKey(const Key('cap19EntryIcon')));
    // Loading spinner never settles; do not pumpAndSettle while gated.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('cap19MoveAlbumPickerLoading')), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsNothing);

    move.folderIdentifiers = const ['cur', 'trips'];
    move.listGate = null;
    await _openMoveSheet(tester);
    expect(find.byKey(const Key('cap19MoveAlbumPickerList')), findsOneWidget);

    // Late completion still returns the first open's snapshot (only current).
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('cap19MoveAlbumPickerList')), findsOneWidget);
    expect(find.byKey(const Key('cap19MoveAlbumPickerEmpty')), findsNothing);
  });

  testWidgets('enableDrag is off for move; barrier dismiss works when idle',
      (tester) async {
    final move = FakeAndroidMoveRepository(
      currentFolderIdentifier: 'cur',
      folderIdentifiers: const ['cur', 'trips'],
    );
    await tester.pumpWidget(_harness(move: move));
    await tester.pumpAndSettle();
    await _openMoveSheet(tester);

    await tester.drag(
      find.byKey(const Key('cap19MoveToAlbumHalfSheet')),
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap19MoveToAlbumHalfSheet')), findsNothing);
  });
}
