import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/cap19_left_swipe_providers.dart';
import 'package:waketok/app/cap30_first_launch_guide_providers.dart';
import 'package:waketok/app/new_round_toast_providers.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/waketok_album_providers.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/authorization/photos_authorization_repository.dart';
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
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/main_browse_shell_page.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../domain/library/fake_waketok_album_store.dart';
import '../domain/source/fake_saved_pool_repository.dart';
import '../features/authorization/permission_ui_test_harness.dart';
import '../library_smoke/fake_album_cover_repository.dart';
import '../library_smoke/fake_album_mutation_repository.dart';
import '../library_smoke/fake_asset_favorite_repository.dart';
import '../library_smoke/fake_asset_share_repository.dart';
import '../library_smoke/fake_asset_soft_delete_repository.dart';
import '../library_smoke/fake_asset_source_repository.dart';
import '../library_smoke/fake_cap19_left_swipe_preferences.dart';
import '../library_smoke/fake_library_catalog_repository.dart';
import '../library_smoke/fake_live_photo_repository.dart';
import '../library_smoke/fake_media_display_repository.dart';
import '../library_smoke/fake_new_round_toast_preferences.dart';
import '../library_smoke/fake_playback_repository.dart';
import '../library_smoke/fake_presentation_metadata_repository.dart';
import '../onboarding/fake_cap30_first_launch_guide_preferences.dart';

void main() {
  Future<void> pumpGate(
    WidgetTester tester, {
    required PhotosAuthorizationRepository repo,
    required FakeAssetSourceRepository sources,
    FakeLibraryCatalogRepository? catalog,
    PlatformCapabilities? capabilities = PlatformCapabilities.android,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (capabilities != null)
            platformCapabilitiesProvider.overrideWithValue(capabilities),
          photosAuthorizationRepositoryProvider.overrideWithValue(repo),
          libraryCatalogRepositoryProvider.overrideWithValue(
            catalog ?? FakeLibraryCatalogRepository(),
          ),
          assetSourceRepositoryProvider.overrideWithValue(sources),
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
          browseAllPrefetchBinderProvider.overrideWith((ref) {}),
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
  }

  ProviderContainer containerOf(WidgetTester tester) {
    return ProviderScope.containerOf(
      tester.element(find.byType(PhotosAccessGate)),
    );
  }

  int roundEpochOf(WidgetTester tester) {
    return containerOf(tester).read(browseSessionProvider).requireValue.roundEpoch;
  }

  Future<void> sendPaused(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
  }

  Future<void> pumpFrames(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> sendResumed(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 350));
    await pumpFrames(tester);
  }

  FakeAssetSourceRepository sourcesWith(List<String> ids) {
    return FakeAssetSourceRepository(
      allIds: ids,
      availabilityById: FakeAssetSourceRepository.deviceLocalForIds(ids),
    );
  }

  testWidgets('limited to full notifies once', (tester) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.limited);
    final sources = sourcesWith(const ['a1']);
    await pumpGate(tester, repo: repo, sources: sources);
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    repo.status = PhotosAccess.full;
    await sendResumed(tester);

    expect(roundEpochOf(tester), before + 1);
  });

  testWidgets('full to limited notifies once', (tester) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.full);
    final sources = sourcesWith(const ['a1', 'a2']);
    await pumpGate(tester, repo: repo, sources: sources);
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    repo.status = PhotosAccess.limited;
    sources.allIds = const ['a1'];
    await sendResumed(tester);

    expect(roundEpochOf(tester), before + 1);
  });

  testWidgets('limited to limited notifies only when the id set changes', (
    tester,
  ) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.limited);
    final sources = sourcesWith(const ['a1', 'a2']);
    await pumpGate(tester, repo: repo, sources: sources);
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    await sendResumed(tester);
    expect(roundEpochOf(tester), before);

    await sendPaused(tester);
    sources.allIds = const ['a2', 'a1'];
    await sendResumed(tester);
    expect(roundEpochOf(tester), before);

    await sendPaused(tester);
    sources.allIds = const ['a1'];
    await sendResumed(tester);
    expect(roundEpochOf(tester), before + 1);
  });

  testWidgets('full to full does not resolve ids or restart', (tester) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.full);
    final sources = sourcesWith(const ['a1']);
    await pumpGate(tester, repo: repo, sources: sources);
    final resolves = sources.resolveCalls;
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    await sendResumed(tester);

    expect(sources.resolveCalls, resolves);
    expect(roundEpochOf(tester), before);
  });

  testWidgets('not determined or denied on either side does nothing', (
    tester,
  ) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.full);
    final sources = sourcesWith(const ['a1']);
    await pumpGate(tester, repo: repo, sources: sources);
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    repo.status = PhotosAccess.denied;
    await sendResumed(tester);
    expect(find.byType(PhotosAccessGate), findsOneWidget);
    expect(repo.status, PhotosAccess.denied);

    repo.status = PhotosAccess.notDetermined;
    await pumpGate(tester, repo: repo, sources: sources);
    await sendPaused(tester);
    repo.status = PhotosAccess.full;
    sources.allIds = const ['a1', 'a2'];
    await sendResumed(tester);
    expect(roundEpochOf(tester), before);
  });

  testWidgets('missing record or a failed resolve does nothing', (tester) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.limited);
    final sources = sourcesWith(const ['a1']);
    await pumpGate(tester, repo: repo, sources: sources);
    final before = roundEpochOf(tester);

    repo.status = PhotosAccess.limited;
    sources.allIds = const ['a2'];
    await sendResumed(tester);
    expect(roundEpochOf(tester), before);

    sources.resolveException = Exception('resolve failed');
    await sendPaused(tester);
    sources.resolveException = null;
    sources.allIds = const ['a3'];
    await sendResumed(tester);
    expect(roundEpochOf(tester), before);
  });

  testWidgets('default capabilities do not add All resolves on pause', (
    tester,
  ) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.limited);
    final sources = sourcesWith(const ['a1']);
    await pumpGate(
      tester,
      repo: repo,
      sources: sources,
      capabilities: PlatformCapabilities.ios,
    );
    final resolves = sources.resolveCalls;
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    sources.allIds = const ['a2'];
    await sendResumed(tester);

    expect(sources.resolveCalls, resolves);
    expect(roundEpochOf(tester), before);
  });

  testWidgets('inactive only does not run the resume check', (tester) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.limited);
    final sources = sourcesWith(const ['a1']);
    await pumpGate(tester, repo: repo, sources: sources);
    final resolves = sources.resolveCalls;
    final before = roundEpochOf(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    sources.allIds = const ['a2'];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 350));
    await pumpFrames(tester);

    expect(sources.resolveCalls, resolves);
    expect(roundEpochOf(tester), before);
  });

  testWidgets('the same change restarts only once', (tester) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.limited);
    final sources = sourcesWith(const ['a1']);
    await pumpGate(tester, repo: repo, sources: sources);
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    sources.allIds = const ['a1', 'a2'];
    await sendResumed(tester);
    expect(roundEpochOf(tester), before + 1);

    await sendPaused(tester);
    await sendResumed(tester);
    expect(roundEpochOf(tester), before + 1);
  });

  testWidgets('a change while Settings is open waits until Browse', (
    tester,
  ) async {
    final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.limited);
    final sources = sourcesWith(const ['a1', 'a2']);
    await pumpGate(tester, repo: repo, sources: sources);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.text(l10n.mainBrowseNavSettings));
    await tester.pumpAndSettle();
    final before = roundEpochOf(tester);

    await sendPaused(tester);
    sources.allIds = const ['a1'];
    await sendResumed(tester);
    expect(roundEpochOf(tester), before);

    await tester.tap(find.text(l10n.mainBrowseNavBrowse));
    await pumpFrames(tester);
    expect(roundEpochOf(tester), before + 1);
  });

  testWidgets('an in-flight first request skips the resume check', (
    tester,
  ) async {
    final repo = ControllablePhotosAuthorizationRepository(
      PhotosAccess.notDetermined,
    );
    repo.grantedAccess = PhotosAccess.limited;
    final hold = Completer<void>();
    repo.requestAccessHold = hold;
    final sources = sourcesWith(const ['a1']);
    await pumpGate(tester, repo: repo, sources: sources);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.text(l10n.permissionRequestContinue));
    await tester.pump();

    final resolves = sources.resolveCalls;
    await sendPaused(tester);
    sources.allIds = const ['a2'];
    await sendResumed(tester);
    expect(sources.resolveCalls, resolves);

    hold.complete();
    await pumpFrames(tester);
  });

  testWidgets(
    'default capabilities refresh library totals before authorization finishes',
    (tester) async {
      final repo = _HoldingCurrentStatusRepository(PhotosAccess.full);
      final catalog = FakeLibraryCatalogRepository();
      final sources = sourcesWith(const ['a1']);
      await pumpGate(
        tester,
        repo: repo,
        sources: sources,
        catalog: catalog,
        capabilities: null,
      );
      final container = containerOf(tester);
      final totalsSub = container.listen(libraryTotalsProvider, (_, _) {});
      addTearDown(totalsSub.close);
      await container.read(libraryTotalsProvider.future);
      final totalsBefore = catalog.totalsCalls;

      repo.holdNextCurrentStatus();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(repo.currentStatusHeld, isTrue);
      expect(catalog.totalsCalls, greaterThan(totalsBefore));

      repo.releaseCurrentStatus();
      await pumpFrames(tester);
    },
  );

  testWidgets(
    'android resume still restarts once if the app pauses again before compare finishes',
    (tester) async {
      final repo = _HoldingCurrentStatusRepository(PhotosAccess.limited);
      final sources = sourcesWith(const ['a1']);
      await pumpGate(tester, repo: repo, sources: sources);
      final before = roundEpochOf(tester);

      await sendPaused(tester);
      sources.allIds = const ['a1', 'a2'];
      repo.holdNextCurrentStatus();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(repo.currentStatusHeld, isTrue);
      expect(roundEpochOf(tester), before);

      await sendPaused(tester);
      repo.releaseCurrentStatus();
      await pumpFrames(tester);
      await sendResumed(tester);

      expect(roundEpochOf(tester), before + 1);
    },
  );

  testWidgets(
    'android capabilities leave the refused page on resume without waiting 300ms',
    (tester) async {
      final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.denied);
      final sources = sourcesWith(const ['a1']);
      await pumpGate(
        tester,
        repo: repo,
        sources: sources,
        capabilities: PlatformCapabilities.android,
      );
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      expect(find.text(l10n.permissionBlockedTitleDenied), findsOneWidget);

      await sendPaused(tester);
      repo.status = PhotosAccess.full;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();

      expect(find.byType(MainBrowseShellPage), findsOneWidget);
      expect(find.text(l10n.permissionBlockedTitleDenied), findsNothing);
    },
  );

  testWidgets(
    'default capabilities keep the refused page until the 300ms resume wait ends',
    (tester) async {
      final repo = ControllablePhotosAuthorizationRepository(PhotosAccess.denied);
      final sources = sourcesWith(const ['a1']);
      await pumpGate(
        tester,
        repo: repo,
        sources: sources,
        capabilities: null,
      );
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      expect(find.text(l10n.permissionBlockedTitleDenied), findsOneWidget);

      await sendPaused(tester);
      repo.status = PhotosAccess.full;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 299));

      expect(find.text(l10n.permissionBlockedTitleDenied), findsOneWidget);
      expect(find.byType(MainBrowseShellPage), findsNothing);

      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      await tester.pump();

      expect(find.byType(MainBrowseShellPage), findsOneWidget);
      expect(find.text(l10n.permissionBlockedTitleDenied), findsNothing);
    },
  );
}

class _HoldingCurrentStatusRepository implements PhotosAuthorizationRepository {
  _HoldingCurrentStatusRepository(this.status);

  PhotosAccess status;
  Completer<void>? _hold;
  bool currentStatusHeld = false;

  void holdNextCurrentStatus() {
    _hold = Completer<void>();
  }

  void releaseCurrentStatus() {
    _hold?.complete();
    _hold = null;
    currentStatusHeld = false;
  }

  @override
  Future<PhotosAccess> currentStatus() async {
    final hold = _hold;
    if (hold != null) {
      currentStatusHeld = true;
      await hold.future;
    }
    return status;
  }

  @override
  Future<PhotosAccess> requestAccess() async => status;

  @override
  Future<void> presentLimitedLibraryPicker() async {}
}
