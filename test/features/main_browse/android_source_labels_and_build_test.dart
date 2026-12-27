import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/saved_pool_providers.dart';
import 'package:waketok/app/smart_album_catalog_provider.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/source/android_system_albums.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_unavailable_reason.dart';
import 'package:waketok/domain/source/persistence_policy.dart';
import 'package:waketok/domain/source/smart_album_boundary.dart';
import 'package:waketok/domain/source/source_pool_definition.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/album_cover_providers.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/main_browse/browse_top_chrome.dart';
import 'package:waketok/features/main_browse/build_pool_scaffold_page.dart';
import 'package:waketok/features/main_browse/composition_source_labels.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../domain/source/fake_saved_pool_repository.dart';
import '../../library_smoke/fake_album_cover_repository.dart';
import '../../library_smoke/fake_asset_source_repository.dart';
import '../authorization/permission_ui_test_harness.dart';

AssetSource _androidFolder({
  required String id,
  required String displayName,
  String? parentFolderName,
  bool isVolumeRoot = false,
  bool onRemovableVolume = false,
  AssetSourceAvailability availability = AssetSourceAvailability.available,
  AssetSourceUnavailableReason? unavailableReason,
  bool shownAsSystemAlbum = false,
}) {
  return AssetSource(
    kind: AssetSourceKind.album,
    id: id,
    displayName: displayName,
    estimatedCount: availability == AssetSourceAvailability.unavailable ? 0 : 2,
    availability: availability,
    canAddContent: false,
    parentFolderName: parentFolderName,
    isVolumeRoot: isVolumeRoot,
    onRemovableVolume: onRemovableVolume,
    unavailableReason: unavailableReason,
    shownAsSystemAlbum: shownAsSystemAlbum,
  );
}

AssetSource _smart(String id, int subtype) {
  return AssetSource(
    kind: AssetSourceKind.smartAlbum,
    id: id,
    displayName: '',
    estimatedCount: 2,
    availability: AssetSourceAvailability.available,
    canAddContent: false,
    collectionSubtype: subtype,
  );
}

void main() {
  late AppLocalizations en;
  late AppLocalizations zh;

  setUpAll(() async {
    en = await AppLocalizations.delegate.load(const Locale('en'));
    zh = await AppLocalizations.delegate.load(
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    );
  });

  group('Android source labels and missing suffixes', () {
    test('assetSourceDisplayLabel formats every Android folder, SD card, root, system album, and iOS combination', () {
      // Phone, Pictures/Trips/ -> Trips / Pictures
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(
            id: 'p:1',
            displayName: 'Trips',
            parentFolderName: 'Pictures',
          ),
        ),
        'Trips / Pictures',
      );
      // Phone, deeper A/B/Trips/ -> Trips / B (immediate parent only)
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(
            id: 'p:2',
            displayName: 'Trips',
            parentFolderName: 'B',
          ),
        ),
        'Trips / B',
      );
      // Phone, top-level Movies/ -> Movies
      expect(
        assetSourceDisplayLabel(en, _androidFolder(id: 'p:3', displayName: 'Movies')),
        'Movies',
      );
      // SD card, Pictures/Trips/ -> Trips / Pictures - SD card
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(
            id: 'sd:1',
            displayName: 'Trips',
            parentFolderName: 'Pictures',
            onRemovableVolume: true,
          ),
        ),
        'Trips / Pictures - SD card',
      );
      // SD card, top-level Movies/ -> Movies - SD card
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(
            id: 'sd:2',
            displayName: 'Movies',
            onRemovableVolume: true,
          ),
        ),
        'Movies - SD card',
      );
      // Volume roots
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(id: 'p:root', displayName: '', isVolumeRoot: true),
        ),
        'Internal storage',
      );
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(
            id: 'sd:root',
            displayName: '',
            isVolumeRoot: true,
            onRemovableVolume: true,
          ),
        ),
        'SD card',
      );
      // ZH SD card & root
      expect(
        assetSourceDisplayLabel(
          zh,
          _androidFolder(
            id: 'sd:1',
            displayName: 'Trips',
            parentFolderName: 'Pictures',
            onRemovableVolume: true,
          ),
        ),
        'Trips / Pictures - SD 卡',
      );
      expect(
        assetSourceDisplayLabel(
          zh,
          _androidFolder(id: 'p:root', displayName: '', isVolumeRoot: true),
        ),
        '内部存储',
      );

      // System Albums stay unchanged with no suffix
      expect(
        assetSourceDisplayLabel(en, _smart(AndroidSystemAlbumIds.screenshots, 211)),
        'Screenshots',
      );
      expect(
        assetSourceDisplayLabel(en, _smart(AndroidSystemAlbumIds.videos, 202)),
        'Videos',
      );
      expect(
        assetSourceDisplayLabel(en, _smart(AndroidSystemAlbumIds.screenRecordings, 220)),
        'Screen Recordings',
      );

      // iOS album and empty displayName fallbacks stay unchanged
      const iosAlbum = AssetSource(
        kind: AssetSourceKind.album,
        id: 'PH-999',
        displayName: 'Summer',
        estimatedCount: 5,
        availability: AssetSourceAvailability.available,
        canAddContent: true,
      );
      expect(assetSourceDisplayLabel(en, iosAlbum), 'Summer');

      const emptyIosAlbum = AssetSource(
        kind: AssetSourceKind.album,
        id: 'PH-123',
        displayName: '',
        estimatedCount: 1,
        availability: AssetSourceAvailability.available,
        canAddContent: true,
      );
      expect(
        assetSourceDisplayLabel(en, emptyIosAlbum, emptyNameFallback: emptyIosAlbum.id),
        'PH-123',
      );
      expect(
        assetSourceDisplayLabel(en, emptyIosAlbum),
        en.mainBrowseCompositionPeekUnknownSource,
      );
    });

    test('compositionPeekLine handles Android missing folders, SD card unavailable without repeating SD card, and legacy camera system album', () {
      final sdNestedUnavailable = _androidFolder(
        id: 'sd:nested',
        displayName: 'Trips',
        parentFolderName: 'Pictures',
        onRemovableVolume: true,
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.storageUnavailable,
      );
      final sdTopUnavailable = _androidFolder(
        id: 'sd:1',
        displayName: 'Movies',
        onRemovableVolume: true,
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.storageUnavailable,
      );
      final sdRootUnavailable = _androidFolder(
        id: 'sd:root',
        displayName: '',
        isVolumeRoot: true,
        onRemovableVolume: true,
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.storageUnavailable,
      );
      final sdNotFound = _androidFolder(
        id: 'sd:3',
        displayName: 'Movies',
        onRemovableVolume: true,
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.notFound,
      );
      final internalNotFound = _androidFolder(
        id: 'p:4',
        displayName: 'Trips',
        parentFolderName: 'Pictures',
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.notFound,
      );
      final liveFolder = _androidFolder(
        id: 'p:5',
        displayName: 'Camera',
        parentFolderName: 'DCIM',
      );
      final catalog = [
        sdNestedUnavailable,
        sdTopUnavailable,
        sdRootUnavailable,
        sdNotFound,
        internalNotFound,
        liveFolder,
      ];

      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'sd:nested'),
          catalog: catalog,
          frozenLabel: 'Trips / Pictures - SD card',
          usesFolderSources: true,
        ),
        'Trips / Pictures (SD card not available)',
      );
      // Even when Temp Pool froze "Movies - SD card", storageUnavailable omits the SD card tag.
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'sd:1'),
          catalog: catalog,
          frozenLabel: 'Movies - SD card',
          usesFolderSources: true,
        ),
        'Movies (SD card not available)',
      );
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'sd:root'),
          catalog: catalog,
          frozenLabel: 'SD card',
          usesFolderSources: true,
        ),
        'SD card (SD card not available)',
      );
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'sd:3'),
          catalog: catalog,
          usesFolderSources: true,
        ),
        'Movies - SD card (Not found)',
      );
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'p:4'),
          catalog: catalog,
          usesFolderSources: true,
        ),
        'Trips / Pictures (Not found)',
      );
      // Legacy saved pool referencing removed 'camera' smartAlbum -> Not found;
      // remaining live sources in the same pool still display normally.
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(
            kind: AssetSourceKind.smartAlbum,
            id: 'camera',
          ),
          catalog: catalog,
          usesFolderSources: true,
        ),
        '${en.mainBrowseCompositionPeekUnknownSource} (Not found)',
      );
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'p:5'),
          catalog: catalog,
          usesFolderSources: true,
        ),
        'Camera / DCIM',
      );
      // Unknown ref under Full on Android -> "Not found"; on iOS -> "Removed from Photos".
      expect(
        compositionPeekSuffix(
          l10n: en,
          access: PhotosAccess.full,
          match: null,
          usesFolderSources: true,
        ),
        'Not found',
      );
      expect(
        compositionPeekSuffix(
          l10n: en,
          access: PhotosAccess.full,
          match: null,
          usesFolderSources: false,
        ),
        'Removed from Photos',
      );
      expect(
        compositionPeekSuffix(
          l10n: en,
          access: PhotosAccess.limited,
          match: null,
          usesFolderSources: true,
        ),
        en.mainBrowseCompositionPeekRequiresFullAccess,
      );
    });
  });

  group('BuildPoolScaffoldPage & Temp chip refresh', () {
    testWidgets(
      'Build catalog distinguishes three same-name folders (two internal with different parents, one SD), selects each separately with distinct Selected labels, excludes unavailable folders, and uses 3 enabled system albums',
      (tester) async {
        final fake = FakeAssetSourceRepository(
          allIds: const ['a1'],
          photosIds: const ['p1'],
          videosIds: const ['v1'],
          extraSources: [
            _androidFolder(
              id: 'p:trip1',
              displayName: 'Trips',
              parentFolderName: 'Pictures',
            ),
            _androidFolder(
              id: 'p:trip2',
              displayName: 'Trips',
              parentFolderName: 'Download',
            ),
            _androidFolder(
              id: 'sd:trip3',
              displayName: 'Trips',
              parentFolderName: 'Pictures',
              onRemovableVolume: true,
            ),
            _androidFolder(
              id: 'sd:missing',
              displayName: 'Ghost',
              parentFolderName: 'Archive',
              onRemovableVolume: true,
              availability: AssetSourceAvailability.unavailable,
              unavailableReason: AssetSourceUnavailableReason.storageUnavailable,
            ),
            _smart(AndroidSystemAlbumIds.favourites, SmartAlbumBoundary.favorites),
            _smart(AndroidSystemAlbumIds.screenRecordings, 220),
            _smart(AndroidSystemAlbumIds.screenshots, 211),
            _smart(AndroidSystemAlbumIds.videos, 202),
          ],
          smartAlbumsWithContentIds: const {
            AndroidSystemAlbumIds.favourites,
            AndroidSystemAlbumIds.screenshots,
            AndroidSystemAlbumIds.videos,
            AndroidSystemAlbumIds.screenRecordings,
          },
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              photosAuthorizationRepositoryProvider.overrideWithValue(
                ControllablePhotosAuthorizationRepository(PhotosAccess.full),
              ),
              assetSourceRepositoryProvider.overrideWithValue(fake),
              albumCoverRepositoryProvider.overrideWithValue(
                FakeAlbumCoverRepository(),
              ),
              savedPoolRepositoryProvider.overrideWithValue(
                FakeSavedPoolRepository(),
              ),
              platformCapabilitiesProvider.overrideWithValue(
                PlatformCapabilities.android,
              ),
              smartAlbumCatalogProvider.overrideWithValue(
                const AndroidSmartAlbumCatalog(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: waketokTheme(Brightness.dark),
              home: const BuildPoolScaffoldPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(BuildPoolScaffoldPage.pageKey), findsOneWidget);

        // All three same-name folders display distinct labels; unavailable folder excluded.
        expect(find.text('Trips / Pictures'), findsOneWidget);
        expect(find.text('Trips / Download'), findsOneWidget);
        expect(find.text('Trips / Pictures - SD card'), findsOneWidget);
        expect(find.textContaining('Ghost'), findsNothing);

        // Select all three individually and verify distinct labels in Selected pane too.
        await tester.tap(
          find.byKey(const Key('mainBrowseBuildPoolCatalog_album_p:trip1')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('mainBrowseBuildPoolCatalog_album_p:trip2')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('mainBrowseBuildPoolCatalog_album_sd:trip3')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Trips / Pictures'), findsNWidgets(2));
        expect(find.text('Trips / Download'), findsNWidgets(2));
        expect(find.text('Trips / Pictures - SD card'), findsNWidgets(2));

        // Favourites & Camera excluded from System Albums; Screenshots, Videos, Screen Recordings present.
        expect(find.text('Favourites'), findsNothing);
        expect(find.text('Camera'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Screenshots'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Screenshots'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Videos'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Videos'), findsWidgets);
        await tester.scrollUntilVisible(
          find.text('Screen Recordings'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Screen Recordings'), findsOneWidget);
      },
    );

    testWidgets(
      'Build catalog shows empty state when only unavailable albums exist',
      (tester) async {
        final fake = FakeAssetSourceRepository(
          allIds: const ['a1'],
          photosIds: const ['p1'],
          videosIds: const ['v1'],
          extraSources: [
            _androidFolder(
              id: 'p:gone',
              displayName: 'Gone',
              availability: AssetSourceAvailability.unavailable,
              unavailableReason: AssetSourceUnavailableReason.notFound,
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              photosAuthorizationRepositoryProvider.overrideWithValue(
                ControllablePhotosAuthorizationRepository(PhotosAccess.full),
              ),
              assetSourceRepositoryProvider.overrideWithValue(fake),
              albumCoverRepositoryProvider.overrideWithValue(
                FakeAlbumCoverRepository(),
              ),
              savedPoolRepositoryProvider.overrideWithValue(
                FakeSavedPoolRepository(),
              ),
              platformCapabilitiesProvider.overrideWithValue(
                PlatformCapabilities.android,
              ),
              smartAlbumCatalogProvider.overrideWithValue(
                const AndroidSmartAlbumCatalog(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: waketokTheme(Brightness.dark),
              home: const BuildPoolScaffoldPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(BuildPoolScaffoldPage.catalogEmptyKey), findsOneWidget);
      },
    );

    testWidgets(
      'tapping active Temp chip invalidates assetSourcesProvider before showing peek',
      (tester) async {
        var listCalls = 0;
        var folderMissing = false;
        final fake = _CountingSourcesRepo(
          onList: () {
            listCalls += 1;
            return [
              _androidFolder(
                id: 'sd:1',
                displayName: 'Movies',
                onRemovableVolume: true,
                availability: folderMissing
                    ? AssetSourceAvailability.unavailable
                    : AssetSourceAvailability.available,
                unavailableReason: folderMissing
                    ? AssetSourceUnavailableReason.storageUnavailable
                    : null,
              ),
            ];
          },
        );
        final container = ProviderContainer(
          overrides: [
            photosAuthorizationRepositoryProvider.overrideWithValue(
              ControllablePhotosAuthorizationRepository(PhotosAccess.full),
            ),
            assetSourceRepositoryProvider.overrideWithValue(fake),
            albumCoverRepositoryProvider.overrideWithValue(
              FakeAlbumCoverRepository(),
            ),
            savedPoolRepositoryProvider.overrideWithValue(
              FakeSavedPoolRepository(),
            ),
            platformCapabilitiesProvider.overrideWithValue(
              PlatformCapabilities.android,
            ),
            smartAlbumCatalogProvider.overrideWithValue(
              const AndroidSmartAlbumCatalog(),
            ),
          ],
        );
        addTearDown(container.dispose);

        // Prime assetSourcesProvider and activate a Temp Pool with Movies - SD card.
        await container.read(assetSourcesProvider.future);
        expect(listCalls, 1);
        container.read(browseChromeStateProvider.notifier).startEphemeralPool(
          SourcePoolDefinition(
            id: 'temp-sd',
            persistencePolicy: PersistencePolicy.ephemeral,
            orderedSourceReferences: const [
              SourceReference(kind: AssetSourceKind.album, id: 'sd:1'),
            ],
          ),
          compositionLabels: const ['Movies - SD card'],
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: waketokTheme(Brightness.dark),
              home: const Scaffold(
                body: BrowseTopChrome(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final callsBeforePeek = listCalls;
        folderMissing = true;

        // Tap active Temp chip -> invalidates assetSourcesProvider and shows fresh unavailable suffix!
        await tester.tap(find.byKey(const Key('mainBrowseTempPoolChip')));
        await tester.pumpAndSettle();

        expect(listCalls, greaterThan(callsBeforePeek));
        expect(find.text('Movies (SD card not available)'), findsOneWidget);
      },
    );

    testWidgets(
      'Build catalog omits shownAsSystemAlbum folder from My Albums, selects System Album once in Selected, and keeps hidden folder named in Saved Pool peek',
      (tester) async {
        final hiddenShots = _androidFolder(
          id: 'p:shots',
          displayName: 'Screenshots',
          parentFolderName: 'Pictures',
          shownAsSystemAlbum: true,
        );
        final hiddenRecs = _androidFolder(
          id: 'p:recs',
          displayName: 'Screen Recordings',
          parentFolderName: 'Movies',
          shownAsSystemAlbum: true,
        );
        final cameraFolder = _androidFolder(
          id: 'p:cam',
          displayName: 'Camera',
          parentFolderName: 'DCIM',
        );
        final fake = FakeAssetSourceRepository(
          allIds: const ['a1'],
          photosIds: const ['p1'],
          videosIds: const ['v1'],
          extraSources: [
            hiddenShots,
            hiddenRecs,
            cameraFolder,
            _smart(AndroidSystemAlbumIds.screenshots, 211),
            _smart(AndroidSystemAlbumIds.videos, 202),
            _smart(AndroidSystemAlbumIds.screenRecordings, 220),
          ],
          smartAlbumsWithContentIds: const {
            AndroidSystemAlbumIds.screenshots,
            AndroidSystemAlbumIds.videos,
            AndroidSystemAlbumIds.screenRecordings,
          },
        );

        // Saved Pool referencing the hidden folder still displays its normal
        // label, not "Not found".
        expect(
          compositionPeekLine(
            l10n: en,
            access: PhotosAccess.full,
            reference: const SourceReference(
              kind: AssetSourceKind.album,
              id: 'p:shots',
            ),
            catalog: [hiddenShots, hiddenRecs, cameraFolder],
            usesFolderSources: true,
          ),
          'Screenshots / Pictures',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              photosAuthorizationRepositoryProvider.overrideWithValue(
                ControllablePhotosAuthorizationRepository(PhotosAccess.full),
              ),
              assetSourceRepositoryProvider.overrideWithValue(fake),
              albumCoverRepositoryProvider.overrideWithValue(
                FakeAlbumCoverRepository(),
              ),
              savedPoolRepositoryProvider.overrideWithValue(
                FakeSavedPoolRepository(),
              ),
              platformCapabilitiesProvider.overrideWithValue(
                PlatformCapabilities.android,
              ),
              smartAlbumCatalogProvider.overrideWithValue(
                const AndroidSmartAlbumCatalog(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: waketokTheme(Brightness.dark),
              home: const BuildPoolScaffoldPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Hidden folders are omitted from My Albums; non-hidden folder remains.
        expect(
          find.byKey(const Key('mainBrowseBuildPoolCatalog_album_p:shots')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('mainBrowseBuildPoolCatalog_album_p:recs')),
          findsNothing,
        );
        expect(find.text('Screenshots / Pictures'), findsNothing);
        expect(find.text('Screen Recordings / Movies'), findsNothing);
        expect(find.text('Camera / DCIM'), findsOneWidget);

        // System Album Screenshots is present and selectable; Selected shows one entry.
        final shotSmartTile = find.byKey(
          const Key('mainBrowseBuildPoolCatalog_smartAlbum_screenshots'),
        );
        expect(shotSmartTile, findsOneWidget);
        await tester.tap(shotSmartTile);
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            const Key('mainBrowseBuildPoolSelected_smartAlbum_screenshots_0'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(BuildPoolScaffoldPage.selectedListKey),
            matching: find.byType(ListTile),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Build hides both system folders but keeps an archive and a Download namesake',
      (tester) async {
        final androidFake = FakeAssetSourceRepository(
          allIds: const ['a1'],
          photosIds: const ['p1'],
          videosIds: const ['v1'],
          extraSources: [
            _androidFolder(
              id: 'p:shots',
              displayName: 'Screenshots',
              parentFolderName: 'Pictures',
              shownAsSystemAlbum: true,
            ),
            _androidFolder(
              id: 'sd:shots',
              displayName: 'Screenshots',
              parentFolderName: 'Pictures',
              onRemovableVolume: true,
              shownAsSystemAlbum: true,
            ),
            _androidFolder(
              id: 'p:archive',
              displayName: 'Old Phone Screenshots',
              parentFolderName: 'Pictures',
            ),
            _androidFolder(
              id: 'p:download',
              displayName: 'Screenshots',
              parentFolderName: 'Download',
            ),
            _smart(AndroidSystemAlbumIds.screenshots, 211),
          ],
          smartAlbumsWithContentIds: const {AndroidSystemAlbumIds.screenshots},
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              photosAuthorizationRepositoryProvider.overrideWithValue(
                ControllablePhotosAuthorizationRepository(PhotosAccess.full),
              ),
              assetSourceRepositoryProvider.overrideWithValue(androidFake),
              albumCoverRepositoryProvider.overrideWithValue(
                FakeAlbumCoverRepository(),
              ),
              savedPoolRepositoryProvider.overrideWithValue(
                FakeSavedPoolRepository(),
              ),
              platformCapabilitiesProvider.overrideWithValue(
                PlatformCapabilities.android,
              ),
              smartAlbumCatalogProvider.overrideWithValue(
                const AndroidSmartAlbumCatalog(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: waketokTheme(Brightness.dark),
              home: const BuildPoolScaffoldPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Screenshots / Pictures'), findsNothing);
        expect(find.text('Screenshots / Pictures - SD card'), findsNothing);
        expect(find.text('Old Phone Screenshots / Pictures'), findsOneWidget);
        expect(find.text('Screenshots / Download'), findsOneWidget);
        expect(
          find.byKey(
            const Key('mainBrowseBuildPoolCatalog_smartAlbum_screenshots'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Build catalog leaves iOS album and smart album lists unchanged',
      (tester) async {
        final iosFake = FakeAssetSourceRepository(
          allIds: const ['a1'],
          photosIds: const ['p1'],
          videosIds: const ['v1'],
          extraSources: const [
            AssetSource(
              kind: AssetSourceKind.album,
              id: 'ios-album-shots',
              displayName: 'Screenshots',
              estimatedCount: 4,
              availability: AssetSourceAvailability.available,
              canAddContent: true,
            ),
            AssetSource(
              kind: AssetSourceKind.smartAlbum,
              id: 'ios-smart-shots',
              displayName: '',
              estimatedCount: 4,
              availability: AssetSourceAvailability.available,
              canAddContent: false,
              collectionSubtype: 211,
            ),
          ],
          smartAlbumsWithContentIds: const {'ios-smart-shots'},
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              photosAuthorizationRepositoryProvider.overrideWithValue(
                ControllablePhotosAuthorizationRepository(PhotosAccess.full),
              ),
              assetSourceRepositoryProvider.overrideWithValue(iosFake),
              albumCoverRepositoryProvider.overrideWithValue(
                FakeAlbumCoverRepository(),
              ),
              savedPoolRepositoryProvider.overrideWithValue(
                FakeSavedPoolRepository(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: waketokTheme(Brightness.dark),
              home: const BuildPoolScaffoldPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(
            const Key('mainBrowseBuildPoolCatalog_album_ios-album-shots'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const Key('mainBrowseBuildPoolCatalog_smartAlbum_ios-smart-shots'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}

class _CountingSourcesRepo extends FakeAssetSourceRepository {
  _CountingSourcesRepo({required this.onList})
    : super(
        allIds: const ['a1'],
        photosIds: const ['p1'],
        videosIds: const ['v1'],
      );

  final List<AssetSource> Function() onList;

  @override
  Future<List<AssetSource>> listAssetSources() async {
    return [
      ...(await super.listAssetSources()),
      ...onList(),
    ];
  }
}
