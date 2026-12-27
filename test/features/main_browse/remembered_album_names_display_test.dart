import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/app/browse/remembering_album_names_asset_source_repository.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/remembered_album_names_provider.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/data/preferences/remembered_album_names_preferences_store.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_repository.dart';
import 'package:waketok/domain/source/asset_source_unavailable_reason.dart';
import 'package:waketok/domain/source/persistence_policy.dart';
import 'package:waketok/domain/source/resolved_source.dart';
import 'package:waketok/domain/source/source_pool_definition.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/main_browse/browse_top_chrome.dart';
import 'package:waketok/features/main_browse/saved_pool_dialogs.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../domain/source/fake_saved_pool_repository.dart';
import '../authorization/permission_ui_test_harness.dart';

AssetSource _album(String id, String name) {
  return AssetSource(
    kind: AssetSourceKind.album,
    id: id,
    displayName: name,
    estimatedCount: 4,
    availability: AssetSourceAvailability.available,
    canAddContent: true,
  );
}

AssetSource _builtInPhotos() {
  return const AssetSource(
    kind: AssetSourceKind.mediaTypePhotos,
    id: 'photos',
    displayName: 'Photos',
    estimatedCount: 20,
    availability: AssetSourceAvailability.available,
    canAddContent: false,
  );
}

class _MutableAssetSourceRepo implements AssetSourceRepository {
  _MutableAssetSourceRepo(this.sources);

  List<AssetSource> sources;

  @override
  Future<List<AssetSource>> listAssetSources() async =>
      List<AssetSource>.of(sources);

  @override
  Future<List<String>> smartAlbumsWithContent(
    List<String> albumIdentifiers,
  ) async =>
      const <String>[];

  @override
  Future<ResolvedSource> resolve(SourceReference reference) async {
    return ResolvedSource(
      sourceId: reference.id,
      assetIdentifiers: const <String>[],
    );
  }

  @override
  Future<Map<String, AssetAvailability>> getAssetAvailabilities(
    List<String> ids,
  ) async =>
      const <String, AssetAvailability>{};
}

Future<BuildContext> _pumpSurfaceHost(
  WidgetTester tester, {
  required AssetSourceRepository assetSources,
  PhotosAccess access = PhotosAccess.full,
  PlatformCapabilities capabilities = PlatformCapabilities.ios,
  Locale locale = const Locale('en'),
  RememberingAlbumNamesAssetSourceRepository? iosWrapper,
  Map<String, String>? rememberedNamesOverride,
}) async {
  late BuildContext hostContext;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        photosAuthorizationRepositoryProvider.overrideWithValue(
          ControllablePhotosAuthorizationRepository(access),
        ),
        assetSourceRepositoryProvider.overrideWithValue(assetSources),
        platformCapabilitiesProvider.overrideWithValue(capabilities),
        if (iosWrapper != null)
          rememberedAlbumNamesListenableProvider.overrideWithValue(
            iosWrapper.rememberedNames,
          ),
        if (rememberedNamesOverride != null)
          rememberedAlbumNamesProvider.overrideWithValue(
            rememberedNamesOverride,
          ),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: waketokTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return hostContext;
}

Future<void> _verifyInBothSurfaces(
  WidgetTester tester, {
  required AssetSourceRepository assetSources,
  required SourcePoolDefinition definition,
  required List<String> expectedLines,
  PhotosAccess access = PhotosAccess.full,
  PlatformCapabilities capabilities = PlatformCapabilities.ios,
  Locale locale = const Locale('en'),
  RememberingAlbumNamesAssetSourceRepository? iosWrapper,
  Map<String, String>? rememberedNamesOverride,
  List<String>? frozenLabelsForPeek,
}) async {
  // Surface 1: Top-leading Pool composition peek popover.
  final peekContext = await _pumpSurfaceHost(
    tester,
    assetSources: assetSources,
    access: access,
    capabilities: capabilities,
    locale: locale,
    iosWrapper: iosWrapper,
    rememberedNamesOverride: rememberedNamesOverride,
  );
  final peekFuture = showCompositionPeekPopover(
    context: peekContext,
    parked: definition,
    frozenLabels: frozenLabelsForPeek,
    title: 'Saved Pool',
  );
  await tester.pumpAndSettle();
  for (final line in expectedLines) {
    expect(
      find.text(line),
      findsOneWidget,
      reason: 'composition peek should display "$line"',
    );
  }
  await tester.tapAt(const Offset(5, 5));
  await tester.pumpAndSettle();
  await peekFuture;

  // Surface 2: Saved Pool Info dialog (skip when testing Ephemeral frozenLabels).
  if (frozenLabelsForPeek != null) {
    return;
  }
  final infoContext = await _pumpSurfaceHost(
    tester,
    assetSources: assetSources,
    access: access,
    capabilities: capabilities,
    locale: locale,
    iosWrapper: iosWrapper,
    rememberedNamesOverride: rememberedNamesOverride,
  );
  final infoFuture = showSavedPoolInfoDialog(
    context: infoContext,
    displayName: 'Saved Pool',
    definition: definition,
  );
  await tester.pumpAndSettle();
  for (final line in expectedLines) {
    expect(
      find.text(line),
      findsOneWidget,
      reason: 'Saved Pool Info dialog should display "$line"',
    );
  }
  await tester.tap(find.byKey(const Key('mainBrowseSavedPoolInfoClose')));
  await tester.pumpAndSettle();
  await infoFuture;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Remembered iOS album names display (peek + Saved Pool Info)', () {
    testWidgets(
      'deleted album in Saved Pool displays Trips (Removed from Photos) including after app restart',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final savedPools = FakeSavedPoolRepository();
        await savedPools.save(
          displayName: 'Holiday',
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-trips'),
            SourceReference.photos,
          ],
        );
        final definition = SourcePoolDefinition(
          id: 'saved-1',
          persistencePolicy: PersistencePolicy.saved,
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-trips'),
            SourceReference.photos,
          ],
        );

        // Session 1: album exists and is listed.
        final inner = _MutableAssetSourceRepo([
          _builtInPhotos(),
          _album('alb-trips', 'Trips'),
        ]);
        final session1 = RememberingAlbumNamesAssetSourceRepository(
          inner: inner,
          store: RememberedAlbumNamesPreferencesStore(preferences: prefs),
          savedPoolRepository: savedPools,
        );
        await session1.listAssetSources();

        // Album is deleted in Photos; Session 2 simulates app restart.
        inner.sources = [_builtInPhotos()];
        final session2 = RememberingAlbumNamesAssetSourceRepository(
          inner: inner,
          store: RememberedAlbumNamesPreferencesStore(preferences: prefs),
          savedPoolRepository: savedPools,
        );

        await _verifyInBothSurfaces(
          tester,
          assetSources: session2,
          iosWrapper: session2,
          definition: definition,
          expectedLines: const ['Trips (Removed from Photos)', 'Photos'],
        );
      },
    );

    testWidgets(
      'renamed then deleted album displays its last seen name in both surfaces',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final savedPools = FakeSavedPoolRepository();
        await savedPools.save(
          displayName: 'Holiday',
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
          ],
        );
        final definition = SourcePoolDefinition(
          id: 'saved-rename',
          persistencePolicy: PersistencePolicy.saved,
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
          ],
        );

        final inner = _MutableAssetSourceRepo([_album('alb-1', 'Trips')]);
        final wrapper = RememberingAlbumNamesAssetSourceRepository(
          inner: inner,
          store: RememberedAlbumNamesPreferencesStore(preferences: prefs),
          savedPoolRepository: savedPools,
        );

        await wrapper.listAssetSources();
        inner.sources = [_album('alb-1', 'Autumn Trips')];
        await wrapper.listAssetSources();
        inner.sources = const [];

        await _verifyInBothSurfaces(
          tester,
          assetSources: wrapper,
          iosWrapper: wrapper,
          definition: definition,
          expectedLines: const ['Autumn Trips (Removed from Photos)'],
        );
      },
    );

    testWidgets(
      'Limited access displays Trips (Requires Full Access) in both surfaces',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final savedPools = FakeSavedPoolRepository();
        await savedPools.save(
          displayName: 'Holiday',
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
          ],
        );
        final definition = SourcePoolDefinition(
          id: 'saved-limited',
          persistencePolicy: PersistencePolicy.saved,
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
          ],
        );

        final inner = _MutableAssetSourceRepo([_album('alb-1', 'Trips')]);
        final wrapper = RememberingAlbumNamesAssetSourceRepository(
          inner: inner,
          store: RememberedAlbumNamesPreferencesStore(preferences: prefs),
          savedPoolRepository: savedPools,
        );

        await wrapper.listAssetSources();
        // Switch to Limited: Photos returns no user albums.
        inner.sources = const [];

        await _verifyInBothSurfaces(
          tester,
          assetSources: wrapper,
          iosWrapper: wrapper,
          access: PhotosAccess.limited,
          definition: definition,
          expectedLines: const ['Trips (Requires Full Access)'],
        );
      },
    );

    testWidgets(
      'never-remembered deleted user album displays Album (Removed from Photos) in EN and 相册 in ZH, while missing smartAlbum keeps Source',
      (tester) async {
        final definition = SourcePoolDefinition(
          id: 'saved-unknown',
          persistencePolicy: PersistencePolicy.saved,
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-never-seen'),
            SourceReference(kind: AssetSourceKind.smartAlbum, id: 'smart-gone'),
          ],
        );
        final inner = _MutableAssetSourceRepo(const []);

        await _verifyInBothSurfaces(
          tester,
          assetSources: inner,
          definition: definition,
          locale: const Locale('en'),
          expectedLines: const [
            'Album (Removed from Photos)',
            'Source (Removed from Photos)',
          ],
        );

        await _verifyInBothSurfaces(
          tester,
          assetSources: inner,
          definition: definition,
          locale: const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
          ),
          expectedLines: const [
            '相册 (已在系统中删除)',
            '来源 (已在系统中删除)',
          ],
        );
      },
    );

    testWidgets(
      'live album displays its live name with no suffix in both surfaces',
      (tester) async {
        final definition = SourcePoolDefinition(
          id: 'saved-live',
          persistencePolicy: PersistencePolicy.saved,
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-live'),
            SourceReference.photos,
          ],
        );
        final inner = _MutableAssetSourceRepo([
          _builtInPhotos(),
          _album('alb-live', 'Trips'),
        ]);

        await _verifyInBothSurfaces(
          tester,
          assetSources: inner,
          definition: definition,
          rememberedNamesOverride: const {'alb-live': 'Stale Remembered'},
          expectedLines: const ['Trips', 'Photos'],
        );
      },
    );

    testWidgets(
      'unsaved Ephemeral Pool still prefers its creation-time frozen label',
      (tester) async {
        final definition = SourcePoolDefinition(
          id: 'eph-1',
          persistencePolicy: PersistencePolicy.ephemeral,
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
          ],
        );
        final inner = _MutableAssetSourceRepo(const []);

        await _verifyInBothSurfaces(
          tester,
          assetSources: inner,
          definition: definition,
          rememberedNamesOverride: const {'alb-1': 'Remembered Later'},
          frozenLabelsForPeek: const ['Frozen At Creation'],
          expectedLines: const ['Frozen At Creation (Removed from Photos)'],
        );
      },
    );

    testWidgets(
      'Android folder names and suffixes remain unchanged',
      (tester) async {
        final definition = SourcePoolDefinition(
          id: 'android-saved',
          persistencePolicy: PersistencePolicy.saved,
          orderedSourceReferences: const [
            SourceReference(kind: AssetSourceKind.album, id: 'p:missing'),
            SourceReference(kind: AssetSourceKind.album, id: 'p:unknown'),
          ],
        );
        final inner = _MutableAssetSourceRepo(const [
          AssetSource(
            kind: AssetSourceKind.album,
            id: 'p:missing',
            displayName: 'Trips',
            estimatedCount: 0,
            availability: AssetSourceAvailability.unavailable,
            canAddContent: false,
            parentFolderName: 'Pictures',
            unavailableReason: AssetSourceUnavailableReason.notFound,
          ),
        ]);

        await _verifyInBothSurfaces(
          tester,
          assetSources: inner,
          capabilities: PlatformCapabilities.android,
          definition: definition,
          rememberedNamesOverride: const {'p:unknown': 'Should Be Ignored'},
          expectedLines: const [
            'Trips / Pictures (Not found)',
            'Source (Not found)',
          ],
        );
      },
    );
  });
}
