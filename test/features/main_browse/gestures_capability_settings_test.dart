import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/cap19_left_swipe_providers.dart';
import 'package:waketok/app/cap30_first_launch_guide_providers.dart';
import 'package:waketok/app/new_round_toast_providers.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/saved_pool_providers.dart';
import 'package:waketok/app/waketok_album_providers.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/features/authorization/photos_access_gate.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/album_cover_providers.dart';
import 'package:waketok/features/library_smoke/album_mutation_providers.dart';
import 'package:waketok/features/library_smoke/asset_favorite_providers.dart';
import 'package:waketok/features/library_smoke/asset_share_providers.dart';
import 'package:waketok/features/library_smoke/asset_soft_delete_providers.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/library_catalog_providers.dart';
import 'package:waketok/features/library_smoke/live_photo_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../domain/library/fake_waketok_album_store.dart';
import '../../domain/source/fake_saved_pool_repository.dart';
import '../../library_smoke/fake_album_cover_repository.dart';
import '../../library_smoke/fake_album_mutation_repository.dart';
import '../../library_smoke/fake_asset_favorite_repository.dart';
import '../../library_smoke/fake_asset_share_repository.dart';
import '../../library_smoke/fake_asset_soft_delete_repository.dart';
import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_cap19_left_swipe_preferences.dart';
import '../../library_smoke/fake_library_catalog_repository.dart';
import '../../library_smoke/fake_live_photo_repository.dart';
import '../../library_smoke/fake_media_display_repository.dart';
import '../../library_smoke/fake_new_round_toast_preferences.dart';
import '../../library_smoke/fake_playback_repository.dart';
import '../../library_smoke/fake_presentation_metadata_repository.dart';
import '../../onboarding/fake_cap30_first_launch_guide_preferences.dart';
import '../authorization/permission_ui_test_harness.dart';

void main() {
  Future<void> pumpShell(
    WidgetTester tester,
    PlatformCapabilities capabilities,
  ) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.full);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformCapabilitiesProvider.overrideWithValue(capabilities),
          photosAuthorizationRepositoryProvider.overrideWithValue(repo),
          libraryCatalogRepositoryProvider.overrideWithValue(
            FakeLibraryCatalogRepository(),
          ),
          assetSourceRepositoryProvider.overrideWithValue(
            FakeAssetSourceRepository(
              allIds: const ['a1'],
              availabilityById: FakeAssetSourceRepository.deviceLocalForIds(
                const ['a1'],
              ),
            ),
          ),
          albumMutationRepositoryProvider.overrideWithValue(
            FakeAlbumMutationRepository(),
          ),
          albumCoverRepositoryProvider.overrideWithValue(
            FakeAlbumCoverRepository(),
          ),
          assetFavoriteRepositoryProvider.overrideWithValue(
            FakeAssetFavoriteRepository(),
          ),
          assetSoftDeleteRepositoryProvider.overrideWithValue(
            FakeAssetSoftDeleteRepository(),
          ),
          assetShareRepositoryProvider.overrideWithValue(
            FakeAssetShareRepository(),
          ),
          cap19LeftSwipePreferencesProvider.overrideWithValue(
            FakeCap19LeftSwipePreferences(),
          ),
          cap30FirstLaunchGuidePreferencesProvider.overrideWithValue(
            FakeCap30FirstLaunchGuidePreferences()..step = 3,
          ),
          newRoundToastPreferencesProvider.overrideWithValue(
            FakeNewRoundToastPreferences(),
          ),
          wakeTokAlbumStoreProvider.overrideWithValue(FakeWakeTokAlbumStore()),
          savedPoolRepositoryProvider.overrideWithValue(
            FakeSavedPoolRepository(),
          ),
          mediaDisplayRepositoryProvider.overrideWithValue(
            FakeMediaDisplayRepository(),
          ),
          playbackRepositoryProvider.overrideWithValue(FakePlaybackRepository()),
          presentationMetadataRepositoryProvider.overrideWithValue(
            FakePresentationMetadataRepository(),
          ),
          livePhotoRepositoryProvider.overrideWithValue(
            FakeLivePhotoRepository(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: waketokTheme(Brightness.light),
          home: const PhotosAccessGate(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.text(l10n.mainBrowseNavSettings));
    await tester.pumpAndSettle();
  }

  testWidgets('default capabilities keep the Gestures section', (tester) async {
    await pumpShell(tester, PlatformCapabilities.ios);
    expect(find.byKey(const Key('cap19GesturesSettingsSection')), findsOneWidget);
  });

  testWidgets('android capabilities hide the Gestures section', (tester) async {
    await pumpShell(tester, PlatformCapabilities.android);
    expect(find.byKey(const Key('cap19GesturesSettingsSection')), findsNothing);
  });

  testWidgets('Listen debug entry follows the capability', (tester) async {
    final entry = find.byKey(const Key('mainBrowseOpenListenDebug'));
    final list = find.byType(ListView);
    await pumpShell(tester, PlatformCapabilities.ios);
    await tester.dragUntilVisible(entry, list, const Offset(0, -300));
    expect(entry, findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pumpShell(tester, PlatformCapabilities.android);
    await tester.dragUntilVisible(
      find.byKey(const Key('mainBrowseOpenLibrarySmokeDebug')),
      list,
      const Offset(0, -300),
    );
    await tester.drag(list, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(entry, findsNothing);
  });
}
