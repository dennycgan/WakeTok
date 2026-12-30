import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/presentation/presentation_file_path.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/cap24_minute_landmark.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_presentation_file_path_repository.dart';
import '../../library_smoke/fake_presentation_metadata_repository.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

FakeAssetSourceRepository _localSources([String id = 'a1']) {
  return FakeAssetSourceRepository(
    allIds: [id],
    availabilityById: FakeAssetSourceRepository.deviceLocalForIds([id]),
  );
}

Future<Cap24MinuteLandmark?> _landmark({
  required AppLocalizations l10n,
  required String assetIdentifier,
}) async {
  return const Cap24MinuteLandmark(
    displayText: '2024-06-01 12:00',
    fromLibrary: true,
  );
}

Future<void> _openMoreSheet(WidgetTester tester, {bool settle = true}) async {
  await ensureShellMediaCoverVisible(tester);
  await tester.tap(find.byKey(const Key('cap24MoreEntryIcon')));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
  expect(find.byKey(const Key('cap24MoreHalfSheet')), findsOneWidget);
}

String? _pathValue(WidgetTester tester) {
  return tester
      .widget<Text>(find.byKey(const Key('cap24MoreSheetFilePathValue')))
      .data;
}

Finder _inMoreSheet(Finder matching) {
  return find.descendant(
    of: find.byKey(const Key('cap24MoreHalfSheet')),
    matching: matching,
  );
}

double _maxHeightFactor(WidgetTester tester) {
  final box = tester.widget<ConstrainedBox>(
    find.byKey(const Key('cap24MoreHalfSheetHeightConstraint')),
  );
  final max = box.constraints.maxHeight;
  final sheetContext = tester.element(
    find.byKey(const Key('cap24MoreHalfSheet')),
  );
  final screenHeight = MediaQuery.sizeOf(sheetContext).height;
  return max / screenHeight;
}

Future<void> _pumpPathSheet(
  WidgetTester tester, {
  required PresentationFilePath path,
}) async {
  await tester.pumpWidget(
    permissionUiHarness(
      repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
      assetSources: _localSources(),
      presentationFilePath: FakePresentationFilePathRepository(path: path),
      minuteLandmarkLoader: _landmark,
    ),
  );
  await tester.pumpAndSettle();
  await _openMoreSheet(tester);
}

void main() {
  testWidgets(
    'W-A5.1-1 null provider: no path row; order and 50% height unchanged',
    (tester) async {
      await tester.pumpWidget(
        permissionUiHarness(
          repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
          assetSources: _localSources(),
          minuteLandmarkLoader: _landmark,
        ),
      );
      await tester.pumpAndSettle();
      await _openMoreSheet(tester);

      expect(
        find.byKey(const Key('cap24MoreSheetFilePathBlock')),
        findsNothing,
      );

      double top(String key) => tester.getTopLeft(find.byKey(Key(key))).dy;
      expect(
        top('cap24MoreSheetLocationSlot'),
        lessThanOrEqualTo(top('cap24MoreSheetFileNameBlock')),
      );
      expect(
        top('cap24MoreSheetFileNameBlock'),
        lessThan(top('cap24MoreSheetFileSizeBlock')),
      );
      expect(
        top('cap24MoreSheetFileSizeBlock'),
        lessThan(top('cap24MoreSheetSavedTimeBlock')),
      );
      expect(
        top('cap24MoreSheetSavedTimeBlock'),
        lessThan(top('cap24MoreSheetAddToAlbum')),
      );
      expect(
        top('cap24MoreSheetAddToAlbum'),
        lessThan(top('cap24SoftDeleteSheetDelete')),
      );
      expect(
        _maxHeightFactor(tester),
        closeTo(kCap19ActionsHalfSheetMaxHeightFactor, 0.001),
      );
    },
  );

  testWidgets(
    'W-A5.1-2 with provider: Location → File path → File name → …; 70% height',
    (tester) async {
      final paths = FakePresentationFilePathRepository(
        path: const PresentationFilePath(
          onRemovableVolume: false,
          relativePath: 'DCIM/Camera/',
        ),
      );
      await tester.pumpWidget(
        permissionUiHarness(
          repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
          assetSources: _localSources(),
          presentationFilePath: paths,
          minuteLandmarkLoader: _landmark,
        ),
      );
      await tester.pumpAndSettle();
      await _openMoreSheet(tester);

      double top(String key) => tester.getTopLeft(find.byKey(Key(key))).dy;
      expect(
        top('cap24MoreSheetLocationSlot'),
        lessThanOrEqualTo(top('cap24MoreSheetFilePathBlock')),
      );
      expect(
        top('cap24MoreSheetFilePathBlock'),
        lessThan(top('cap24MoreSheetFileNameBlock')),
      );
      expect(
        top('cap24MoreSheetFileNameBlock'),
        lessThan(top('cap24MoreSheetFileSizeBlock')),
      );
      expect(
        _maxHeightFactor(tester),
        closeTo(kCap24MoreHalfSheetMaxHeightFactorWithFilePath, 0.001),
      );
      expect(_pathValue(tester)!.replaceAll('\u200B', ''),
          'Internal storage/DCIM/Camera');
      expect(_inMoreSheet(find.text('File path')), findsOneWidget);
    },
  );

  testWidgets('W-A5.1-3a internal storage strips trailing slash', (
    tester,
  ) async {
    await _pumpPathSheet(
      tester,
      path: const PresentationFilePath(
        onRemovableVolume: false,
        relativePath: 'Pictures/Screenshots/',
      ),
    );
    expect(
      _pathValue(tester)!.replaceAll('\u200B', ''),
      'Internal storage/Pictures/Screenshots',
    );
  });

  testWidgets('W-A5.1-3b SD card path', (tester) async {
    await _pumpPathSheet(
      tester,
      path: const PresentationFilePath(
        onRemovableVolume: true,
        relativePath: 'Movies/Trips/2024/',
      ),
    );
    expect(
      _pathValue(tester)!.replaceAll('\u200B', ''),
      'SD card/Movies/Trips/2024',
    );
  });

  testWidgets('W-A5.1-3c volume root shows storage label only', (tester) async {
    await _pumpPathSheet(
      tester,
      path: const PresentationFilePath(
        onRemovableVolume: false,
        relativePath: '/',
      ),
    );
    expect(_pathValue(tester)!.replaceAll('\u200B', ''), 'Internal storage');
  });

  testWidgets('W-A5.1-4 loading blank; failure is em dash; requested once', (
    tester,
  ) async {
    final gate = Completer<void>();
    final paths = FakePresentationFilePathRepository(filePathGate: gate);
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationFilePath: paths,
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    expect(paths.requestCount, 0);

    await _openMoreSheet(tester, settle: false);
    expect(find.byKey(const Key('cap24MoreSheetFilePathTitle')), findsOneWidget);
    expect(_pathValue(tester), '');
    expect(_inMoreSheet(find.text('—')), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(
      _pathValue(tester)!.replaceAll('\u200B', ''),
      'Internal storage/DCIM/Camera',
    );
    expect(paths.requestCount, 1);
    expect(paths.lastAssetIdentifier, 'a1');
  });

  testWidgets('W-A5.1-5 failed path request keeps title; value is em dash', (
    tester,
  ) async {
    final paths = FakePresentationFilePathRepository(throwOnRequest: true);
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationFilePath: paths,
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    expect(find.byKey(const Key('cap24MoreSheetFilePathTitle')), findsOneWidget);
    expect(_pathValue(tester), '—');
  });

  testWidgets(
    'W-A5.1-6 360x640: 74-char SD path + Saved time; Delete visible; path full',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 74 characters of folder path after the SD card prefix and slash.
      const folder = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijkl';
      expect(folder.length, 74);

      final paths = FakePresentationFilePathRepository(
        path: const PresentationFilePath(
          onRemovableVolume: true,
          relativePath: '$folder/',
        ),
      );
      await tester.pumpWidget(
        permissionUiHarness(
          repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
          assetSources: _localSources(),
          presentationFilePath: paths,
          minuteLandmarkLoader: _landmark,
        ),
      );
      await tester.pumpAndSettle();
      await _openMoreSheet(tester);

      final display = _pathValue(tester)!;
      expect(display.contains('\u200B'), isTrue);
      expect(display.replaceAll('\u200B', ''), 'SD card/$folder');
      final pathText = tester.widget<Text>(
        find.byKey(const Key('cap24MoreSheetFilePathValue')),
      );
      expect(pathText.maxLines, isNull);
      expect(pathText.overflow, anyOf(isNull, TextOverflow.clip));

      expect(
        find.byKey(const Key('cap24MoreSheetSavedTimeBlock')),
        findsOneWidget,
      );

      final sheetContext = tester.element(
        find.byKey(const Key('cap24MoreHalfSheet')),
      );
      expect(MediaQuery.sizeOf(sheetContext), const Size(360, 640));
      expect(
        _maxHeightFactor(tester),
        closeTo(kCap24MoreHalfSheetMaxHeightFactorWithFilePath, 0.001),
      );

      final scrollable = find.descendant(
        of: find.byKey(const Key('cap24MoreHalfSheet')),
        matching: find.byType(Scrollable),
      );
      final position =
          tester.state<ScrollableState>(scrollable).position;
      expect(position.pixels, 0);
      expect(position.maxScrollExtent, 0);

      final deleteRect = tester.getRect(
        find.byKey(const Key('cap24SoftDeleteSheetDelete')),
      );
      final sheetRect = tester.getRect(
        find.byKey(const Key('cap24MoreHalfSheet')),
      );
      expect(deleteRect.bottom, lessThanOrEqualTo(sheetRect.bottom + 0.5));
      expect(deleteRect.top, greaterThanOrEqualTo(sheetRect.top - 0.5));
    },
  );

  testWidgets('W-A5.2-file-name path provider wraps file name', (tester) async {
    const longName =
        'VeryLongAndroidFileName_ABCDEFGHIJKLMNOPQRSTUVWXYZ_0123456789.jpg';
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationFilePath: FakePresentationFilePathRepository(
          path: const PresentationFilePath(
            onRemovableVolume: false,
            relativePath: 'Pictures/Trips/',
          ),
        ),
        presentationMetadata: FakePresentationMetadataRepository(
          fileNameById: {'a1': longName},
        ),
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    final wrapText = tester.widget<Text>(
      find.byKey(const Key('cap24MoreSheetFileNameValue')),
    );
    expect(wrapText.maxLines, isNull);
    expect(wrapText.overflow, TextOverflow.visible);
  });

  testWidgets('W-A5.2-file-name null path provider keeps ellipsis', (
    tester,
  ) async {
    const longName =
        'VeryLongAndroidFileName_ABCDEFGHIJKLMNOPQRSTUVWXYZ_0123456789.jpg';
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationMetadata: FakePresentationMetadataRepository(
          fileNameById: {'a1': longName},
        ),
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    final ellipsisText = tester.widget<Text>(
      find.byKey(const Key('cap24MoreSheetFileNameValue')),
    );
    expect(ellipsisText.maxLines, 1);
    expect(ellipsisText.overflow, TextOverflow.ellipsis);
  });

  testWidgets(
    'W-A5.2-360x640: long SD path + 60-char name; wrap; scroll keeps Delete',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const folder =
          'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijkl';
      expect(folder.length, 74);
      const fileName =
          'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrst.jpg';
      expect(fileName.length, 60);

      await tester.pumpWidget(
        permissionUiHarness(
          repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
          assetSources: _localSources(),
          presentationFilePath: FakePresentationFilePathRepository(
            path: const PresentationFilePath(
              onRemovableVolume: true,
              relativePath: '$folder/',
            ),
          ),
          presentationMetadata: FakePresentationMetadataRepository(
            fileNameById: {'a1': fileName},
          ),
          minuteLandmarkLoader: _landmark,
        ),
      );
      await tester.pumpAndSettle();
      await _openMoreSheet(tester);

      final pathText = tester.widget<Text>(
        find.byKey(const Key('cap24MoreSheetFilePathValue')),
      );
      expect(pathText.maxLines, isNull);
      expect(
        _pathValue(tester)!.replaceAll('\u200B', ''),
        'SD card/$folder',
      );

      final nameText = tester.widget<Text>(
        find.byKey(const Key('cap24MoreSheetFileNameValue')),
      );
      expect(nameText.maxLines, isNull);
      expect(nameText.overflow, TextOverflow.visible);
      expect(nameText.data, fileName);
      expect(
        find.byKey(const Key('cap24MoreSheetSavedTimeBlock')),
        findsOneWidget,
      );

      final sheetContext = tester.element(
        find.byKey(const Key('cap24MoreHalfSheet')),
      );
      final valueStyle = Theme.of(sheetContext).textTheme.bodyMedium;
      expect(nameText.style?.fontSize, valueStyle?.fontSize);
      expect(pathText.style?.fontSize, valueStyle?.fontSize);

      final scrollable = find.descendant(
        of: find.byKey(const Key('cap24MoreHalfSheet')),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable).position;
      if (position.maxScrollExtent > 0) {
        await tester.drag(scrollable, Offset(0, -position.maxScrollExtent));
        await tester.pumpAndSettle();
      }

      final deleteRect = tester.getRect(
        find.byKey(const Key('cap24SoftDeleteSheetDelete')),
      );
      final sheetRect = tester.getRect(
        find.byKey(const Key('cap24MoreHalfSheet')),
      );
      expect(deleteRect.bottom, lessThanOrEqualTo(sheetRect.bottom + 0.5));
      expect(deleteRect.top, greaterThanOrEqualTo(sheetRect.top - 0.5));
    },
  );
}
