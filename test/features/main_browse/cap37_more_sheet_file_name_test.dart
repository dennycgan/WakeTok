import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/features/main_browse/cap24_minute_landmark.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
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

String? _fileNameValue(WidgetTester tester) {
  return tester
      .widget<Text>(find.byKey(const Key('cap24MoreSheetFileNameValue')))
      .data;
}

Finder _inMoreSheet(Finder matching) {
  return find.descendant(
    of: find.byKey(const Key('cap24MoreHalfSheet')),
    matching: matching,
  );
}

void main() {
  testWidgets('W-37.1-1 order: Location → File name → File size → Saved time → '
      'Add to Album → Delete', (tester) async {
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    double top(String key) => tester.getTopLeft(find.byKey(Key(key))).dy;

    final location = top('cap24MoreSheetLocationSlot');
    final name = top('cap24MoreSheetFileNameBlock');
    final size = top('cap24MoreSheetFileSizeBlock');
    final saved = top('cap24MoreSheetSavedTimeBlock');
    final add = top('cap24MoreSheetAddToAlbum');
    final delete = top('cap24SoftDeleteSheetDelete');

    expect(location, lessThanOrEqualTo(name));
    expect(name, lessThan(size));
    expect(size, lessThan(saved));
    expect(saved, lessThan(add));
    expect(add, lessThan(delete));
  });

  testWidgets('W-37.1-2 loading: title shown; value blank; no em dash', (
    tester,
  ) async {
    final gate = Completer<void>();
    final presentation = FakePresentationMetadataRepository(fileNameGate: gate);
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationMetadata: presentation,
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester, settle: false);

    expect(
      find.byKey(const Key('cap24MoreSheetFileNameTitle')),
      findsOneWidget,
    );
    expect(_inMoreSheet(find.text('File name')), findsOneWidget);
    expect(_fileNameValue(tester), '');
    expect(_inMoreSheet(find.text('—')), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_fileNameValue(tester), 'IMG_8285');
  });

  testWidgets(
    'W-37.1-3 resolved name is shown; requested once for current item',
    (tester) async {
      final presentation = FakePresentationMetadataRepository(
        fileNameById: {'a1': 'Mac Export Final'},
      );
      await tester.pumpWidget(
        permissionUiHarness(
          repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
          assetSources: _localSources(),
          presentationMetadata: presentation,
          minuteLandmarkLoader: _landmark,
        ),
      );
      await tester.pumpAndSettle();
      expect(presentation.fileNameCalls, 0);

      await _openMoreSheet(tester);

      expect(_fileNameValue(tester), 'Mac Export Final');
      expect(presentation.fileNameCalls, 1);
      expect(presentation.fileNameRequestedIds, ['a1']);
    },
  );

  testWidgets('W-37.1-4 null name keeps title; value is em dash', (
    tester,
  ) async {
    final presentation = FakePresentationMetadataRepository(
      fileNameById: {'a1': null},
    );
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationMetadata: presentation,
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    expect(
      find.byKey(const Key('cap24MoreSheetFileNameTitle')),
      findsOneWidget,
    );
    expect(_fileNameValue(tester), '—');
  });

  testWidgets('W-37.1-5 failed request keeps title; value is em dash', (
    tester,
  ) async {
    final presentation = FakePresentationMetadataRepository(
      fileNameError: PlatformException(code: AppError.assetUnavailable.name),
    );
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationMetadata: presentation,
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    expect(
      find.byKey(const Key('cap24MoreSheetFileNameTitle')),
      findsOneWidget,
    );
    expect(_fileNameValue(tester), '—');
  });

  testWidgets('W-37.1-6 long name is one line with trailing ellipsis', (
    tester,
  ) async {
    final longName = 'Very long file name ${'segment ' * 20}end';
    final presentation = FakePresentationMetadataRepository(
      fileNameById: {'a1': longName},
    );
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationMetadata: presentation,
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    final text = tester.widget<Text>(
      find.byKey(const Key('cap24MoreSheetFileNameValue')),
    );
    expect(text.data, longName);
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);

    final nameHeight = tester
        .getSize(find.byKey(const Key('cap24MoreSheetFileNameValue')))
        .height;
    final sizeHeight = tester
        .getSize(find.byKey(const Key('cap24MoreSheetFileSizeValue')))
        .height;
    expect(nameHeight, sizeHeight);
  });

  testWidgets('W-37.1-7 zh-Hans title is 文件名', (tester) async {
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        locale: const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hans',
        ),
        assetSources: _localSources(),
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester);

    expect(_inMoreSheet(find.text('文件名')), findsOneWidget);
    expect(_inMoreSheet(find.text('文件大小')), findsOneWidget);
    expect(_fileNameValue(tester), 'IMG_8285');
  });

  testWidgets(
    'W-37.1-8 375×667 with every row shown: sheet content does not scroll',
    (tester) async {
      tester.view.physicalSize = const Size(375 * 3, 667 * 3);
      tester.view.devicePixelRatio = 3;
      tester.view.padding = const FakeViewPadding(top: 20 * 3);
      tester.view.viewPadding = const FakeViewPadding(top: 20 * 3);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        permissionUiHarness(
          repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
          assetSources: _localSources(),
          minuteLandmarkLoader: _landmark,
        ),
      );
      await tester.pumpAndSettle();
      await _openMoreSheet(tester);

      for (final key in [
        'cap24MoreSheetFileNameBlock',
        'cap24MoreSheetFileSizeBlock',
        'cap24MoreSheetSavedTimeBlock',
        'cap24MoreSheetAddToAlbum',
        'cap24SoftDeleteSheetDelete',
      ]) {
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }

      final scrollable = find.descendant(
        of: find.byKey(const Key('cap24MoreHalfSheet')),
        matching: find.byType(Scrollable),
      );
      final position = tester.state<ScrollableState>(scrollable.first).position;
      expect(position.maxScrollExtent, 0);

      final sheet = tester.getRect(find.byKey(const Key('cap24MoreHalfSheet')));
      expect(sheet.height, lessThanOrEqualTo(667 * 0.5));
      final delete = tester.getRect(
        find.byKey(const Key('cap24SoftDeleteSheetDelete')),
      );
      expect(delete.bottom, lessThanOrEqualTo(sheet.bottom));
    },
  );

  testWidgets('W-37.1-9 dismiss before file name resolves: no late setState', (
    tester,
  ) async {
    final gate = Completer<void>();
    FlutterErrorDetails? caught;
    final oldHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      caught = details;
      oldHandler?.call(details);
    };
    addTearDown(() => FlutterError.onError = oldHandler);

    final presentation = FakePresentationMetadataRepository(
      fileNameGate: gate,
      fileNameById: {'a1': 'SHOULD_NOT_PAINT'},
    );
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: _localSources(),
        presentationMetadata: presentation,
        minuteLandmarkLoader: _landmark,
      ),
    );
    await tester.pumpAndSettle();
    await _openMoreSheet(tester, settle: false);

    Navigator.of(
      tester.element(find.byKey(const Key('cap24MoreHalfSheet'))),
    ).pop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap24MoreHalfSheet')), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();

    expect(caught, isNull);
    expect(find.text('SHOULD_NOT_PAINT'), findsNothing);
  });

  testWidgets(
    'W-37.1-10 File name uses the same title and value styles as File size',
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

      TextStyle? style(String key) =>
          tester.widget<Text>(find.byKey(Key(key))).style;
      expect(
        style('cap24MoreSheetFileNameTitle'),
        style('cap24MoreSheetFileSizeTitle'),
      );
      expect(
        style('cap24MoreSheetFileNameValue'),
        style('cap24MoreSheetFileSizeValue'),
      );
      expect(
        tester.getSize(find.byKey(const Key('cap24MoreSheetFileNameBlock'))),
        tester.getSize(find.byKey(const Key('cap24MoreSheetFileSizeBlock'))),
      );
      final nameBottom = tester
          .getBottomLeft(find.byKey(const Key('cap24MoreSheetFileNameBlock')))
          .dy;
      final sizeTop = tester
          .getTopLeft(find.byKey(const Key('cap24MoreSheetFileSizeBlock')))
          .dy;
      expect(sizeTop - nameBottom, 16);
    },
  );
}
