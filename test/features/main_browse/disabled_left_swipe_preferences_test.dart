import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/cap19_left_swipe_providers.dart';
import 'package:waketok/app/cap30_first_launch_guide_providers.dart';
import 'package:waketok/app/new_round_toast_providers.dart';
import 'package:waketok/app/saved_pool_providers.dart';
import 'package:waketok/app/waketok_album_providers.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/library/disabled_left_swipe_preferences.dart';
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
import 'package:waketok/features/main_browse/cap19_left_swipe_session.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../domain/library/fake_waketok_album_store.dart';
import '../../domain/source/fake_saved_pool_repository.dart';
import '../../library_smoke/fake_album_cover_repository.dart';
import '../../library_smoke/fake_album_mutation_repository.dart';
import '../../library_smoke/fake_asset_favorite_repository.dart';
import '../../library_smoke/fake_asset_share_repository.dart';
import '../../library_smoke/fake_asset_soft_delete_repository.dart';
import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_library_catalog_repository.dart';
import '../../library_smoke/fake_live_photo_repository.dart';
import '../../library_smoke/fake_media_display_repository.dart';
import '../../library_smoke/fake_new_round_toast_preferences.dart';
import '../../library_smoke/fake_playback_repository.dart';
import '../../library_smoke/fake_presentation_metadata_repository.dart';
import '../../onboarding/fake_cap30_first_launch_guide_preferences.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

void main() {
  setUp(Cap19LeftSwipeGuideSession.resetForTest);
  tearDown(Cap19LeftSwipeGuideSession.resetForTest);

  test('disabled left-swipe preferences stay off and ignore writes', () async {
    const prefs = DisabledLeftSwipePreferences();
    expect(await prefs.isLeftSwipeAddEnabled(), isFalse);
    expect(await prefs.isLeftSwipeGuideEnabled(), isFalse);
    await prefs.setLeftSwipeAddEnabled(true);
    await prefs.setLeftSwipeGuideEnabled(true);
    expect(await prefs.isLeftSwipeAddEnabled(), isFalse);
    expect(await prefs.isLeftSwipeGuideEnabled(), isFalse);
  });

  testWidgets('disabled left-swipe preferences do not append or show the guide', (
    tester,
  ) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.full);
    final mutations = FakeAlbumMutationRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          photosAuthorizationRepositoryProvider.overrideWithValue(repo),
          libraryCatalogRepositoryProvider.overrideWithValue(
            FakeLibraryCatalogRepository(),
          ),
          assetSourceRepositoryProvider.overrideWithValue(
            FakeAssetSourceRepository(
              allIds: const ['asset-1'],
              availabilityById: FakeAssetSourceRepository.deviceLocalForIds(
                const ['asset-1'],
              ),
            ),
          ),
          albumMutationRepositoryProvider.overrideWithValue(mutations),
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
            const DisabledLeftSwipePreferences(),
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

    expect(find.byKey(const Key('cap19LeftSwipeGuide')), findsNothing);

    await ensureShellMediaCoverVisible(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PageView)),
    );
    await gesture.moveBy(const Offset(-100, 4));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(mutations.addCalls, 0);
  });
}
