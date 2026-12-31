import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/android_video_surface.dart';
import 'package:waketok/app/browse/android_asset_source_repository.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/browse/remembering_album_names_asset_source_repository.dart';
import 'package:waketok/app/browse/snapshot_clearing_android_delete_repository.dart';
import 'package:waketok/app/browse/snapshot_clearing_android_move_repository.dart';
import 'package:waketok/app/browse/snapshot_invalidating_album_mutation_repository.dart';
import 'package:waketok/app/cap19_left_swipe_providers.dart';
import 'package:waketok/app/cap30_first_launch_guide_providers.dart';
import 'package:waketok/app/mute_preferences_providers.dart';
import 'package:waketok/app/new_round_toast_providers.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/remembered_album_names_provider.dart';
import 'package:waketok/app/saved_pool_providers.dart';
import 'package:waketok/app/smart_album_catalog_provider.dart';
import 'package:waketok/app/third_party_licenses.dart';
import 'package:waketok/app/video_surface_providers.dart';
import 'package:waketok/app/waketok_album_providers.dart';
import 'package:waketok/core/gestures/delayed_release_scroll_behavior.dart';
import 'package:waketok/core/theme/app_text_baseline.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/data/local/drift_saved_pool_repository.dart';
import 'package:waketok/data/local/waketok_database.dart';
import 'package:waketok/data/preferences/cap19_left_swipe_preferences_store.dart';
import 'package:waketok/data/preferences/cap30_first_launch_guide_preferences_store.dart';
import 'package:waketok/data/preferences/mute_preferences_store.dart';
import 'package:waketok/data/preferences/new_round_toast_preferences_store.dart';
import 'package:waketok/data/preferences/remembered_album_names_preferences_store.dart';
import 'package:waketok/data/preferences/remembered_source_names_preferences_store.dart';
import 'package:waketok/data/preferences/waketok_album_preferences_store.dart';
import 'package:waketok/domain/library/album_cover_repository.dart';
import 'package:waketok/domain/library/cap19_left_swipe_preferences.dart';
import 'package:waketok/domain/library/disabled_left_swipe_preferences.dart';
import 'package:waketok/domain/listen/listen_repository.dart';
import 'package:waketok/domain/listen/unsupported_listen_repository.dart';
import 'package:waketok/domain/live_photo/live_photo_repository.dart';
import 'package:waketok/domain/live_photo/unsupported_live_photo_repository.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/source/android_system_albums.dart';
import 'package:waketok/domain/source/asset_source_repository.dart';
import 'package:waketok/features/authorization/open_app_settings.dart';
import 'package:waketok/features/authorization/photos_access_gate.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/album_cover_providers.dart';
import 'package:waketok/features/library_smoke/album_mutation_providers.dart';
import 'package:waketok/features/library_smoke/android_delete_providers.dart';
import 'package:waketok/features/library_smoke/android_move_providers.dart';
import 'package:waketok/features/library_smoke/asset_favorite_providers.dart';
import 'package:waketok/features/library_smoke/asset_share_providers.dart';
import 'package:waketok/features/library_smoke/asset_soft_delete_providers.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/library_catalog_providers.dart';
import 'package:waketok/features/library_smoke/live_photo_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';
import 'package:waketok/app/listen_repository_provider.dart';
import 'package:waketok/l10n/app_localizations.dart';
import 'package:waketok/l10n/locale_resolution.dart';
import 'package:waketok/platform/android_folder_gateway.dart';
import 'package:waketok/platform/android_media_mutation_gateway.dart';
import 'package:waketok/platform/android_platform_gateway.dart';
import 'package:waketok/platform/android_playback_gateway.dart';
import 'package:waketok/platform/listen_gateway.dart';
import 'package:waketok/platform/live_photo_gateway.dart';
import 'package:waketok/platform/photo_library_gateway.dart';
import 'package:waketok/platform/playback_gateway.dart';

Future<void> main() async {
  if (kReleaseMode) {
    final releaseDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null && message.startsWith('WT18.5')) {
        return;
      }
      releaseDebugPrint(message, wrapWidth: wrapWidth);
    };
  }
  WidgetsFlutterBinding.ensureInitialized();
  registerThirdPartyLicenses();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);
  final isAndroid = Platform.isAndroid;
  final gateway = PhotoLibraryGateway();
  final androidPlayback = isAndroid ? AndroidPlaybackGateway() : null;
  final playback = androidPlayback ?? PlaybackGateway();
  final LivePhotoRepository livePhoto = isAndroid
      ? const UnsupportedLivePhotoRepository()
      : LivePhotoGateway();
  final ListenRepository listen = isAndroid
      ? const UnsupportedListenRepository()
      : ListenGateway();
  final wakeTokAlbumStore = WakeTokAlbumPreferencesStore();
  final Cap19LeftSwipePreferences cap19LeftSwipePreferences = isAndroid
      ? const DisabledLeftSwipePreferences()
      : Cap19LeftSwipePreferencesStore();
  final cap30FirstLaunchGuidePreferences =
      Cap30FirstLaunchGuidePreferencesStore();
  final newRoundToastPreferences = NewRoundToastPreferencesStore();
  final mutePreferences = MutePreferencesStore();
  // Cap 36: apply the saved Mute value before the first frame and first video.
  final initialMuted = await mutePreferences.isMuted();
  final savedPoolRepository = DriftSavedPoolRepository(
    WaketokDatabase.defaults(),
  );
  final androidFolderGateway = isAndroid ? AndroidFolderGateway() : null;
  final androidMediaMutationGateway =
      isAndroid ? AndroidMediaMutationGateway() : null;
  final androidAssetSources = androidFolderGateway == null
      ? null
      : AndroidAssetSourceRepository(
          builtInRepository: gateway,
          folderRepository: androidFolderGateway,
          rememberedNamesStore: RememberedSourceNamesPreferencesStore(),
          savedPoolRepository: savedPoolRepository,
        );
  final iosAssetSources = isAndroid
      ? null
      : RememberingAlbumNamesAssetSourceRepository(
          inner: gateway,
          store: RememberedAlbumNamesPreferencesStore(),
          savedPoolRepository: savedPoolRepository,
        );
  final AssetSourceRepository assetSourceRepository =
      androidAssetSources ?? iosAssetSources!;
  final AlbumCoverRepository albumCoverRepository =
      androidAssetSources ?? gateway;
  runApp(
    ProviderScope(
      overrides: [
        photosAuthorizationRepositoryProvider.overrideWithValue(gateway),
        libraryCatalogRepositoryProvider.overrideWithValue(gateway),
        assetSourceRepositoryProvider.overrideWithValue(assetSourceRepository),
        if (iosAssetSources != null)
          rememberedAlbumNamesListenableProvider.overrideWithValue(
            iosAssetSources.rememberedNames,
          ),
        albumMutationRepositoryProvider.overrideWith((ref) {
          return SnapshotInvalidatingAlbumMutationRepository(
            inner: gateway,
            onMembershipChanged: (albumId) {
              ref
                  .read(browseSnapshotCacheProvider.notifier)
                  .invalidateEntriesContainingAlbum(albumId);
            },
          );
        }),
        albumCoverRepositoryProvider.overrideWithValue(albumCoverRepository),
        assetFavoriteRepositoryProvider.overrideWithValue(gateway),
        assetSoftDeleteRepositoryProvider.overrideWithValue(gateway),
        assetShareRepositoryProvider.overrideWithValue(gateway),
        wakeTokAlbumStoreProvider.overrideWithValue(wakeTokAlbumStore),
        cap19LeftSwipePreferencesProvider.overrideWithValue(
          cap19LeftSwipePreferences,
        ),
        cap30FirstLaunchGuidePreferencesProvider.overrideWithValue(
          cap30FirstLaunchGuidePreferences,
        ),
        newRoundToastPreferencesProvider.overrideWithValue(
          newRoundToastPreferences,
        ),
        mutePreferencesProvider.overrideWithValue(mutePreferences),
        initialMuteProvider.overrideWithValue(initialMuted),
        savedPoolRepositoryProvider.overrideWithValue(savedPoolRepository),
        mediaDisplayRepositoryProvider.overrideWithValue(gateway),
        presentationMetadataRepositoryProvider.overrideWithValue(gateway),
        playbackRepositoryProvider.overrideWithValue(playback),
        livePhotoRepositoryProvider.overrideWithValue(livePhoto),
        listenRepositoryProvider.overrideWithValue(listen),
        if (androidPlayback != null) ...[
          videoSurfaceBuilderProvider.overrideWithValue(
            (assetIdentifier) => AndroidVideoSurface(
              assetIdentifier: assetIdentifier,
              surface: androidPlayback.surface,
              magnification: androidPlayback.magnification,
            ),
          ),
          playbackSystemStopsProvider.overrideWithValue(
            androidPlayback.systemStops,
          ),
        ],
        if (isAndroid) ...[
          platformCapabilitiesProvider.overrideWithValue(
            PlatformCapabilities.android,
          ),
          smartAlbumCatalogProvider.overrideWithValue(
            const AndroidSmartAlbumCatalog(),
          ),
          browseLibraryStateReaderProvider.overrideWithValue(
            androidFolderGateway!.libraryState,
          ),
          presentationFilePathRepositoryProvider.overrideWithValue(
            androidMediaMutationGateway,
          ),
          androidMoveRepositoryProvider.overrideWith((ref) {
            return SnapshotClearingAndroidMoveRepository(
              inner: androidMediaMutationGateway!,
              onMoved: () {
                ref.read(browseSnapshotCacheProvider.notifier).clear();
              },
            );
          }),
          androidDeleteRepositoryProvider.overrideWith((ref) {
            return SnapshotClearingAndroidDeleteRepository(
              inner: androidMediaMutationGateway!,
              onDeleted: () {
                ref.read(browseSnapshotCacheProvider.notifier).clear();
              },
            );
          }),
          openAppSettingsProvider.overrideWithValue(
            AndroidPlatformGateway().openAppSettings,
          ),
        ],
      ],
      child: const WakeTokApp(),
    ),
  );
}

/// Root app: l10n + theme (ADR-U / ADR-009) + Riverpod (ADR-010).
class WakeTokApp extends ConsumerWidget {
  const WakeTokApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final capabilities = ref.watch(platformCapabilitiesProvider);
    final followsSystemLocale = capabilities.followsSystemLocale;
    return MaterialApp(
      scrollBehavior: capabilities.preservesDelayedReleaseVelocity
          ? const DelayedReleaseScrollBehavior()
          : null,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: followsSystemLocale ? null : const Locale('en'),
      localeListResolutionCallback: followsSystemLocale
          ? (locales, supportedLocales) {
              return resolveAppLocale(locales);
            }
          : null,
      theme: waketokTheme(Brightness.light),
      darkTheme: waketokTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      builder: appRootBuilder,
      home: const PhotosAccessGate(),
    );
  }
}
