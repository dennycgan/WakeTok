import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/cap19_left_swipe_providers.dart';
import 'package:waketok/app/cap30_first_launch_guide_providers.dart';
import 'package:waketok/app/new_round_toast_providers.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/waketok_album_providers.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/library_catalog_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';
import 'package:waketok/l10n/app_localizations.dart';
import 'package:waketok/main.dart';

import '../domain/library/fake_waketok_album_store.dart';
import '../features/authorization/permission_ui_test_harness.dart';
import '../library_smoke/fake_asset_source_repository.dart';
import '../library_smoke/fake_cap19_left_swipe_preferences.dart';
import '../library_smoke/fake_library_catalog_repository.dart';
import '../library_smoke/fake_media_display_repository.dart';
import '../library_smoke/fake_new_round_toast_preferences.dart';
import '../library_smoke/fake_playback_repository.dart';
import '../library_smoke/fake_presentation_metadata_repository.dart';
import '../onboarding/fake_cap30_first_launch_guide_preferences.dart';

void main() {
  Future<void> pumpApp(
    WidgetTester tester, {
    PlatformCapabilities? capabilities,
  }) async {
    tester.platformDispatcher.localesTestValue = const <Locale>[Locale('zh')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final repo = ControllablePhotosAuthorizationRepository(
      PhotosAccess.notDetermined,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          photosAuthorizationRepositoryProvider.overrideWithValue(repo),
          libraryCatalogRepositoryProvider.overrideWithValue(
            FakeLibraryCatalogRepository(),
          ),
          assetSourceRepositoryProvider.overrideWithValue(
            FakeAssetSourceRepository(),
          ),
          mediaDisplayRepositoryProvider.overrideWithValue(
            FakeMediaDisplayRepository(),
          ),
          playbackRepositoryProvider.overrideWithValue(FakePlaybackRepository()),
          presentationMetadataRepositoryProvider.overrideWithValue(
            FakePresentationMetadataRepository(),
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
          if (capabilities != null)
            platformCapabilitiesProvider.overrideWithValue(capabilities),
        ],
        child: const WakeTokApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('android capabilities keep English when the system language is Chinese', (
    tester,
  ) async {
    await pumpApp(tester, capabilities: PlatformCapabilities.android);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).first),
    )!;
    expect(l10n.permissionRequestContinue, 'Allow Photo Access and Start');
  });

  testWidgets('default capabilities follow Chinese when the system language is Chinese', (
    tester,
  ) async {
    await pumpApp(tester);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).first),
    )!;
    expect(l10n.permissionRequestContinue, '授权相册开始刷');
  });
}
