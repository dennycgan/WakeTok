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
import 'package:waketok/features/main_browse/smart_album_labels.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../domain/source/fake_saved_pool_repository.dart';
import '../../library_smoke/fake_album_cover_repository.dart';
import '../../library_smoke/fake_asset_source_repository.dart';
import '../authorization/permission_ui_test_harness.dart';

AssetSource _androidFolder({
  required String id,
  required String displayName,
  String? parentPathLabel,
  bool isVolumeRoot = false,
  bool onRemovableVolume = false,
  AssetSourceAvailability availability = AssetSourceAvailability.available,
  AssetSourceUnavailableReason? unavailableReason,
}) {
  return AssetSource(
    kind: AssetSourceKind.album,
    id: id,
    displayName: displayName,
    estimatedCount: availability == AssetSourceAvailability.unavailable ? 0 : 2,
    availability: availability,
    canAddContent: false,
    parentPathLabel: parentPathLabel,
    isVolumeRoot: isVolumeRoot,
    onRemovableVolume: onRemovableVolume,
    unavailableReason: unavailableReason,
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
    test('smartAlbumDisplayLabel supports Camera subtype in EN and ZH', () {
      expect(smartAlbumDisplayLabel(en, androidCameraSmartAlbumSubtype), 'Camera');
      expect(smartAlbumDisplayLabel(zh, androidCameraSmartAlbumSubtype), '相机');
    });

    test('assetSourceDisplayLabel formats all Android location combinations and preserves iOS empty-name fallbacks', () {
      expect(
        assetSourceDisplayLabel(en, _androidFolder(id: 'p:1', displayName: 'Trips')),
        'Trips',
      );
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(id: 'p:2', displayName: 'Trips', parentPathLabel: 'Pictures'),
        ),
        'Trips · Pictures',
      );
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(id: 'sd:1', displayName: 'Trips', onRemovableVolume: true),
        ),
        'Trips · SD card',
      );
      expect(
        assetSourceDisplayLabel(
          en,
          _androidFolder(
            id: 'sd:2',
            displayName: 'Trips',
            parentPathLabel: 'Pictures',
            onRemovableVolume: true,
          ),
        ),
        'Trips · Pictures · SD card',
      );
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
      expect(
        assetSourceDisplayLabel(
          zh,
          _androidFolder(id: 'sd:1', displayName: 'Trips', onRemovableVolume: true),
        ),
        'Trips · SD 卡',
      );
      expect(
        assetSourceDisplayLabel(
          zh,
          _androidFolder(id: 'p:root', displayName: '', isVolumeRoot: true),
        ),
        '内部存储',
      );

      // iOS empty displayName fallbacks: Build passes source.id, Peek defaults to "Source".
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

    test('compositionPeekLine and suffix handle Android notFound and storageUnavailable without repeating SD card', () {
      final sdUnavailable = _androidFolder(
        id: 'sd:1',
        displayName: 'Movies',
        onRemovableVolume: true,
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.storageUnavailable,
      );
      final sdDupUnavailable = _androidFolder(
        id: 'sd:2',
        displayName: 'Trips',
        parentPathLabel: 'Pictures',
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
        displayName: 'Trips',
        onRemovableVolume: true,
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.notFound,
      );
      final internalNotFound = _androidFolder(
        id: 'p:4',
        displayName: 'Trips',
        availability: AssetSourceAvailability.unavailable,
        unavailableReason: AssetSourceUnavailableReason.notFound,
      );
      final catalog = [
        sdUnavailable,
        sdDupUnavailable,
        sdRootUnavailable,
        sdNotFound,
        internalNotFound,
      ];

      // Even when Temp Pool froze "Movies · SD card", storageUnavailable omits the SD card tag.
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'sd:1'),
          catalog: catalog,
          frozenLabel: 'Movies · SD card',
          usesFolderSources: true,
        ),
        'Movies (SD card not available)',
      );
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'sd:2'),
          catalog: catalog,
          frozenLabel: 'Trips · Pictures · SD card',
          usesFolderSources: true,
        ),
        'Trips · Pictures (SD card not available)',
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
        'Trips · SD card (Not found)',
      );
      expect(
        compositionPeekLine(
          l10n: en,
          access: PhotosAccess.full,
          reference: const SourceReference(kind: AssetSourceKind.album, id: 'p:4'),
          catalog: catalog,
          usesFolderSources: true,
        ),
        'Trips (Not found)',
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
      'Build catalog hides unavailable folders, formats location tags, and uses injected AndroidSmartAlbumCatalog',
      (tester) async {
        final fake = FakeAssetSourceRepository(
          allIds: const ['a1'],
          photosIds: const ['p1'],
          videosIds: const ['v1'],
          extraSources: [
            _androidFolder(
              id: 'p:live',
              displayName: 'Trips',
              parentPathLabel: 'Pictures',
            ),
            _androidFolder(
              id: 'sd:missing',
              displayName: 'Ghost',
              onRemovableVolume: true,
              availability: AssetSourceAvailability.unavailable,
              unavailableReason: AssetSourceUnavailableReason.storageUnavailable,
            ),
            _smart(AndroidSystemAlbumIds.favourites, SmartAlbumBoundary.favorites),
            _smart(AndroidSystemAlbumIds.screenRecordings, 220),
            _smart(AndroidSystemAlbumIds.camera, androidCameraSmartAlbumSubtype),
            _smart(AndroidSystemAlbumIds.screenshots, 211),
            _smart(AndroidSystemAlbumIds.videos, 202),
          ],
          smartAlbumsWithContentIds: const {
            AndroidSystemAlbumIds.favourites,
            AndroidSystemAlbumIds.camera,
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

        // Live folder visible with parentPathLabel; unavailable folder excluded.
        expect(find.text('Trips · Pictures'), findsOneWidget);
        expect(find.textContaining('Ghost'), findsNothing);

        // Select folder and verify Selected pane uses the same unified formatter.
        await tester.tap(find.text('Trips · Pictures'));
        await tester.pumpAndSettle();
        expect(find.text('Trips · Pictures'), findsNWidgets(2));

        // Favourites excluded on Android; Camera, Screenshots, Videos, Screen Recordings present.
        expect(find.text('Favourites'), findsNothing);
        expect(find.text('Camera'), findsOneWidget);
        expect(find.text('Screenshots'), findsOneWidget);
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

        // Prime assetSourcesProvider and activate a Temp Pool with Movies · SD card.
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
          compositionLabels: const ['Movies · SD card'],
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
