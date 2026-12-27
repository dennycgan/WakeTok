import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/library/album_cover_repository.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/source/android_folder_repository.dart';
import 'package:waketok/domain/source/android_system_albums.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_repository.dart';
import 'package:waketok/domain/source/asset_source_unavailable_reason.dart';
import 'package:waketok/domain/source/remembered_source_names_store.dart';
import 'package:waketok/domain/source/resolved_source.dart';
import 'package:waketok/domain/source/saved_pool_repository.dart';
import 'package:waketok/domain/source/source_reference.dart';

/// Android source catalog and cover repository (Cap A4).
///
/// Combines built-in All / Photos / Videos (delegated to [builtInRepository])
/// with MediaStore folder sources and Android system albums from
/// [folderRepository]. Shares one folder-catalog cache across source listing,
/// smart-album non-empty checks, resolution, and cover lookups.
class AndroidAssetSourceRepository
    implements AssetSourceRepository, AlbumCoverRepository {
  AndroidAssetSourceRepository({
    required AssetSourceRepository builtInRepository,
    required AndroidFolderRepository folderRepository,
    required RememberedSourceNamesStore rememberedNamesStore,
    required SavedPoolRepository savedPoolRepository,
  }) : _builtInRepository = builtInRepository,
       _folderRepository = folderRepository,
       _rememberedNamesStore = rememberedNamesStore,
       _savedPoolRepository = savedPoolRepository;

  final AssetSourceRepository _builtInRepository;
  final AndroidFolderRepository _folderRepository;
  final RememberedSourceNamesStore _rememberedNamesStore;
  final SavedPoolRepository _savedPoolRepository;

  AndroidFolderCatalog? _cachedCatalog;
  Future<AndroidFolderCatalog>? _inFlightCatalogLoad;
  Map<String, String> _coverAssetIdBySourceId = const {};

  bool _loadedPersistedNames = false;
  Map<String, RememberedSourceName> _persistedNames = const {};
  final Map<String, RememberedSourceName> _sessionSeenNames =
      <String, RememberedSourceName>{};

  Future<AndroidFolderCatalog> _loadCatalog() {
    final inFlight = _inFlightCatalogLoad;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _fetchOrReuseCatalog();
    _inFlightCatalogLoad = future;
    return future.whenComplete(() {
      if (identical(_inFlightCatalogLoad, future)) {
        _inFlightCatalogLoad = null;
      }
    });
  }

  Future<AndroidFolderCatalog> _fetchOrReuseCatalog() async {
    final cached = _cachedCatalog;
    if (cached != null) {
      try {
        final currentState = await _folderRepository.libraryState();
        if (currentState == cached.libraryState) {
          return cached;
        }
      } catch (error) {
        // Treat a libraryState read failure as a change and re-list folders.
        debugPrint('android folder catalog libraryState check failed: $error');
      }
    }

    final fresh = await _folderRepository.listFolders(
      videoMatch: AndroidSmartAlbumCatalog.screenRecordingVideoMatch,
    );
    _updateCachedCatalog(fresh);
    return fresh;
  }

  void _updateCachedCatalog(AndroidFolderCatalog catalog) {
    _cachedCatalog = catalog;
    final covers = <String, String>{};
    for (final folder in catalog.folders) {
      covers[folder.folderIdentifier] = folder.cover.assetIdentifier;
    }
    if (catalog.folders.isNotEmpty) {
      for (final spec in AndroidSmartAlbumCatalog.enabledEntries) {
        final match = AndroidSmartAlbumCatalog.evaluate(spec, catalog);
        final cover = match.cover;
        if (cover != null) {
          covers[spec.id] = cover.assetIdentifier;
        }
      }
    }
    _coverAssetIdBySourceId = covers;
  }

  static bool _isPartialAccess(AndroidFolderCatalog catalog) {
    return catalog.folders.isEmpty &&
        (catalog.photoCount > 0 || catalog.videoCount > 0);
  }

  @override
  Future<List<AssetSource>> listAssetSources() async {
    final catalog = await _loadCatalog();
    final totalCount = catalog.photoCount + catalog.videoCount;

    final builtIns = <AssetSource>[
      AssetSource(
        kind: AssetSourceKind.entireLibrary,
        id: SourceReference.all.id,
        displayName: '',
        estimatedCount: totalCount,
        availability: totalCount > 0
            ? AssetSourceAvailability.available
            : AssetSourceAvailability.empty,
        canAddContent: false,
      ),
      AssetSource(
        kind: AssetSourceKind.mediaTypePhotos,
        id: SourceReference.photos.id,
        displayName: '',
        estimatedCount: catalog.photoCount,
        availability: catalog.photoCount > 0
            ? AssetSourceAvailability.available
            : AssetSourceAvailability.empty,
        canAddContent: false,
      ),
      AssetSource(
        kind: AssetSourceKind.mediaTypeVideos,
        id: SourceReference.videos.id,
        displayName: '',
        estimatedCount: catalog.videoCount,
        availability: catalog.videoCount > 0
            ? AssetSourceAvailability.available
            : AssetSourceAvailability.empty,
        canAddContent: false,
      ),
    ];

    if (catalog.folders.isEmpty) {
      // Partial access (or genuinely empty library): return built-ins only,
      // omit missing folders and system albums, and do not modify remembered
      // names so no false "Not found" labels are produced.
      return builtIns;
    }

    final sortedFolders = List<AndroidFolder>.from(catalog.folders)
      ..sort(_compareFolders);
    final foldersById = <String, AndroidFolder>{
      for (final folder in sortedFolders) folder.folderIdentifier: folder,
    };
    final systemMatches = <AndroidSystemAlbumMatch>[
      for (final spec in AndroidSmartAlbumCatalog.enabledEntries)
        AndroidSmartAlbumCatalog.evaluate(spec, catalog),
    ];
    final hiddenFolderIds = <String>{};
    for (final match in systemMatches) {
      if (match.hasContent && match.folderIdentifiers.length == 1) {
        final folderId = match.folderIdentifiers.single;
        final folder = foldersById[folderId];
        if (folder != null && match.itemCount == folder.itemCount) {
          hiddenFolderIds.add(folderId);
        }
      }
    }

    final liveFolderIds = <String>{};
    final liveSources = <AssetSource>[];
    for (final folder in sortedFolders) {
      final id = folder.folderIdentifier;
      liveFolderIds.add(id);
      final isRoot = _isVolumeRoot(folder);
      liveSources.add(
        AssetSource(
          kind: AssetSourceKind.album,
          id: id,
          displayName: isRoot ? '' : folder.displayName,
          estimatedCount: folder.itemCount,
          availability: folder.itemCount > 0
              ? AssetSourceAvailability.available
              : AssetSourceAvailability.empty,
          canAddContent: false,
          parentFolderName: _parentFolderName(folder),
          isVolumeRoot: isRoot,
          onRemovableVolume: folder.onRemovableVolume,
          shownAsSystemAlbum: hiddenFolderIds.contains(id),
        ),
      );
    }

    await _syncRememberedNames(catalog: catalog);

    final volumeNames = catalog.volumeNames.toSet();
    final missingEntries = <RememberedSourceName>[
      for (final entry in _sessionSeenNames.values)
        if (!liveFolderIds.contains(entry.sourceId)) entry,
    ]..sort(_compareRememberedNames);

    final missingSources = <AssetSource>[
      for (final entry in missingEntries)
        AssetSource(
          kind: AssetSourceKind.album,
          id: entry.sourceId,
          displayName: entry.displayName,
          estimatedCount: 0,
          availability: AssetSourceAvailability.unavailable,
          canAddContent: false,
          parentFolderName: entry.parentFolderName,
          isVolumeRoot: entry.isVolumeRoot,
          onRemovableVolume: entry.onRemovableVolume,
          unavailableReason: volumeNames.contains(entry.volumeName)
              ? AssetSourceUnavailableReason.notFound
              : AssetSourceUnavailableReason.storageUnavailable,
        ),
    ];

    final systemSources = <AssetSource>[
      for (final match in systemMatches) _systemAlbumSource(match),
    ];

    return <AssetSource>[
      ...builtIns,
      ...liveSources,
      ...missingSources,
      ...systemSources,
    ];
  }

  AssetSource _systemAlbumSource(AndroidSystemAlbumMatch match) {
    final spec = match.spec;
    return AssetSource(
      kind: AssetSourceKind.smartAlbum,
      id: spec.id,
      displayName: '',
      estimatedCount: match.itemCount,
      availability: match.hasContent
          ? AssetSourceAvailability.available
          : AssetSourceAvailability.empty,
      canAddContent: false,
      collectionSubtype: spec.subtype,
    );
  }

  Future<void> _syncRememberedNames({
    required AndroidFolderCatalog catalog,
  }) async {
    var persistedLoaded = _loadedPersistedNames;
    if (!persistedLoaded) {
      try {
        final loaded = await _rememberedNamesStore.loadAll();
        _persistedNames = Map<String, RememberedSourceName>.from(loaded);
        for (final entry in loaded.entries) {
          _sessionSeenNames.putIfAbsent(entry.key, () => entry.value);
        }
        _loadedPersistedNames = true;
        persistedLoaded = true;
      } catch (error) {
        // Never block listing or log folder names.
        debugPrint(
          'remembered source names load failed: ${error.runtimeType}',
        );
      }
    }

    final liveEntries = <String, RememberedSourceName>{};
    for (final folder in catalog.folders) {
      final id = folder.folderIdentifier;
      final isRoot = _isVolumeRoot(folder);
      liveEntries[id] = RememberedSourceName(
        sourceId: id,
        displayName: isRoot ? '' : folder.displayName,
        parentFolderName: _parentFolderName(folder),
        isVolumeRoot: isRoot,
        volumeName: folder.volumeName,
        onRemovableVolume: folder.onRemovableVolume,
      );
    }

    // Keep every folder seen in this process so unsaved Temp Pools can still
    // name missing folders and explain why they are unavailable.
    _sessionSeenNames.addAll(liveEntries);

    if (!persistedLoaded) {
      return;
    }

    Map<String, RememberedSourceName> nextPersisted;
    try {
      final savedPools = await _savedPoolRepository.loadAll();
      final savedAlbumIds = <String>{
        for (final pool in savedPools)
          for (final ref in pool.orderedSourceReferences)
            if (ref.kind == AssetSourceKind.album) ref.id,
      };
      nextPersisted = <String, RememberedSourceName>{...liveEntries};
      for (final id in savedAlbumIds) {
        if (nextPersisted.containsKey(id)) {
          continue;
        }
        final remembered = _sessionSeenNames[id];
        if (remembered != null) {
          nextPersisted[id] = remembered;
        }
      }
    } catch (error) {
      // Cannot read Saved Pools: merge without pruning.
      debugPrint(
        'saved pools load failed while updating remembered names: '
        '${error.runtimeType}',
      );
      nextPersisted = <String, RememberedSourceName>{
        ..._persistedNames,
        ...liveEntries,
      };
    }

    if (_rememberedMapsEqual(_persistedNames, nextPersisted)) {
      return;
    }

    try {
      await _rememberedNamesStore.saveAll(nextPersisted);
      _persistedNames = nextPersisted;
    } catch (error) {
      // Never block listing or log folder names.
      debugPrint('remembered source names save failed: ${error.runtimeType}');
    }
  }

  @override
  Future<ResolvedSource> resolve(SourceReference reference) async {
    switch (reference.kind) {
      case AssetSourceKind.entireLibrary:
      case AssetSourceKind.mediaTypePhotos:
      case AssetSourceKind.mediaTypeVideos:
        return _builtInRepository.resolve(reference);
      case AssetSourceKind.album:
        return _resolveAlbum(reference);
      case AssetSourceKind.smartAlbum:
        return _resolveSmartAlbum(reference);
    }
  }

  Future<ResolvedSource> _resolveAlbum(SourceReference reference) async {
    final ids = await _folderRepository.resolveFolders(<String>[reference.id]);
    if (ids.isNotEmpty) {
      return ResolvedSource(
        sourceId: reference.id,
        assetIdentifiers: ids,
      );
    }

    final catalog = await _loadCatalog();
    if (_isPartialAccess(catalog)) {
      throw PlatformException(code: AppError.unauthorized.name);
    }
    throw PlatformException(code: AppError.albumUnavailable.name);
  }

  Future<ResolvedSource> _resolveSmartAlbum(SourceReference reference) async {
    final spec = AndroidSmartAlbumCatalog.byId(reference.id);
    if (spec == null || !spec.enabled) {
      throw PlatformException(code: AppError.albumUnavailable.name);
    }

    final catalog = await _loadCatalog();
    if (_isPartialAccess(catalog)) {
      throw PlatformException(code: AppError.unauthorized.name);
    }

    if (spec.kind == AndroidSystemAlbumKind.videos) {
      final resolved = await _builtInRepository.resolve(SourceReference.videos);
      return ResolvedSource(
        sourceId: reference.id,
        assetIdentifiers: resolved.assetIdentifiers,
        assetAvailabilityById: resolved.assetAvailabilityById,
      );
    }

    final match = AndroidSmartAlbumCatalog.evaluate(spec, catalog);
    if (!match.hasContent) {
      return ResolvedSource(
        sourceId: reference.id,
        assetIdentifiers: const <String>[],
      );
    }

    final ids = await _folderRepository.resolveFolders(
      match.folderIdentifiers,
      videoMatch: match.usesVideoMatch
          ? AndroidSmartAlbumCatalog.screenRecordingVideoMatch
          : null,
    );
    return ResolvedSource(
      sourceId: reference.id,
      assetIdentifiers: ids,
    );
  }

  @override
  Future<Map<String, AssetAvailability>> getAssetAvailabilities(
    List<String> assetIdentifiers,
  ) {
    return _builtInRepository.getAssetAvailabilities(assetIdentifiers);
  }

  @override
  Future<List<String>> smartAlbumsWithContent(
    List<String> albumIdentifiers,
  ) async {
    if (albumIdentifiers.isEmpty) {
      return const <String>[];
    }
    final catalog = _cachedCatalog ?? await _loadCatalog();
    if (catalog.folders.isEmpty) {
      return const <String>[];
    }
    final nonEmptyIds = <String>{};
    for (final spec in AndroidSmartAlbumCatalog.enabledEntries) {
      if (AndroidSmartAlbumCatalog.evaluate(spec, catalog).hasContent) {
        nonEmptyIds.add(spec.id);
      }
    }
    return <String>[
      for (final id in albumIdentifiers)
        if (nonEmptyIds.contains(id)) id,
    ];
  }

  @override
  Future<Uint8List?> requestCoverThumbnail(
    String albumIdentifier, {
    required int targetSizePx,
  }) async {
    final assetId = _coverAssetIdBySourceId[albumIdentifier];
    if (assetId == null) {
      return null;
    }
    return _folderRepository.requestCover(
      assetId,
      targetSizePx: targetSizePx,
    );
  }

  @override
  Future<Uint8List?> requestFavoritesSmartAlbumCoverThumbnail({
    required int targetSizePx,
  }) async {
    return null;
  }

  static bool _isVolumeRoot(AndroidFolder folder) {
    return folder.displayName.isEmpty ||
        AndroidSmartAlbumCatalog.relativePathSegments(
          folder.relativePath,
        ).isEmpty;
  }

  static String? _parentFolderName(AndroidFolder folder) {
    if (_isVolumeRoot(folder)) {
      return null;
    }
    final segments = AndroidSmartAlbumCatalog.relativePathSegments(
      folder.relativePath,
    );
    if (segments.length < 2) {
      return null;
    }
    return segments[segments.length - 2];
  }

  static int _compareFolders(AndroidFolder a, AndroidFolder b) {
    final byName = a.displayName.toLowerCase().compareTo(
      b.displayName.toLowerCase(),
    );
    if (byName != 0) {
      return byName;
    }
    final byPath = a.relativePath.toLowerCase().compareTo(
      b.relativePath.toLowerCase(),
    );
    if (byPath != 0) {
      return byPath;
    }
    return a.folderIdentifier.compareTo(b.folderIdentifier);
  }

  static int _compareRememberedNames(
    RememberedSourceName a,
    RememberedSourceName b,
  ) {
    final byName = a.displayName.toLowerCase().compareTo(
      b.displayName.toLowerCase(),
    );
    if (byName != 0) {
      return byName;
    }
    return a.sourceId.compareTo(b.sourceId);
  }

  static bool _rememberedMapsEqual(
    Map<String, RememberedSourceName> a,
    Map<String, RememberedSourceName> b,
  ) {
    if (a.length != b.length) {
      return false;
    }
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}
