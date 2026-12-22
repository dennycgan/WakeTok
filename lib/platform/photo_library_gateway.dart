import 'dart:async';
import 'dart:typed_data';

import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/authorization/photos_authorization_repository.dart';
import 'package:waketok/domain/library/album_cover_repository.dart';
import 'package:waketok/domain/library/album_mutation_repository.dart';
import 'package:waketok/domain/library/asset_favorite_repository.dart';
import 'package:waketok/domain/library/asset_share_repository.dart';
import 'package:waketok/domain/library/asset_soft_delete_repository.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/library/library_asset.dart';
import 'package:waketok/domain/library/library_catalog_repository.dart';
import 'package:waketok/domain/library/library_media_kind.dart';
import 'package:waketok/domain/library/library_page.dart';
import 'package:waketok/domain/library/library_totals.dart';
import 'package:waketok/domain/playback/media_display_repository.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/domain/presentation/file_size_semantics.dart';
import 'package:waketok/domain/presentation/presentation_media_kind.dart';
import 'package:waketok/domain/presentation/presentation_metadata.dart';
import 'package:waketok/domain/presentation/presentation_metadata_repository.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_repository.dart';
import 'package:waketok/domain/source/resolved_source.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart' as pigeon;
import 'package:waketok/platform/playback_gateway.dart';

/// Maps Pigeon [AuthStatus] → domain [PhotosAccess].
PhotosAccess photosAccessFromAuthStatus(pigeon.AuthStatus status) {
  switch (status) {
    case pigeon.AuthStatus.notDetermined:
      return PhotosAccess.notDetermined;
    case pigeon.AuthStatus.authorized:
      return PhotosAccess.full;
    case pigeon.AuthStatus.limited:
      return PhotosAccess.limited;
    case pigeon.AuthStatus.denied:
      return PhotosAccess.denied;
    case pigeon.AuthStatus.restricted:
      return PhotosAccess.restricted;
  }
}

LibraryMediaKind libraryMediaKindFromPigeon(pigeon.MediaKind kind) {
  switch (kind) {
    case pigeon.MediaKind.image:
      return LibraryMediaKind.image;
    case pigeon.MediaKind.video:
      return LibraryMediaKind.video;
    case pigeon.MediaKind.livePhoto:
      return LibraryMediaKind.livePhoto;
    case pigeon.MediaKind.unknown:
      return LibraryMediaKind.unknown;
  }
}

PresentationMediaKind presentationMediaKindFromPigeon(pigeon.MediaKind kind) {
  switch (kind) {
    case pigeon.MediaKind.image:
      return PresentationMediaKind.image;
    case pigeon.MediaKind.video:
      return PresentationMediaKind.video;
    case pigeon.MediaKind.livePhoto:
      return PresentationMediaKind.livePhoto;
    case pigeon.MediaKind.unknown:
      return PresentationMediaKind.unknown;
  }
}

FileSizeSemantics? fileSizeSemanticsFromPigeon(
  pigeon.FileSizeSemantics? value,
) {
  if (value == null) {
    return null;
  }
  switch (value) {
    case pigeon.FileSizeSemantics.primaryResource:
      return FileSizeSemantics.primaryResource;
    case pigeon.FileSizeSemantics.localVideoUrl:
      return FileSizeSemantics.localVideoUrl;
    case pigeon.FileSizeSemantics.currentImageRepresentation:
      return FileSizeSemantics.currentImageRepresentation;
    case pigeon.FileSizeSemantics.unknownUnavailable:
      return FileSizeSemantics.unknownUnavailable;
  }
}

PresentationMetadata presentationMetadataFromDto(
  pigeon.PresentationMetadataDto dto,
) {
  DateTime? createdAt;
  final ms = dto.creationDateMs;
  if (ms != null) {
    createdAt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  }
  final kind = presentationMediaKindFromPigeon(dto.mediaKind);
  // ADR-053 defense: Live never carries Animated (Host should already clear).
  final isAnimated =
      kind == PresentationMediaKind.livePhoto ? false : dto.isAnimated;
  return PresentationMetadata(
    assetIdentifier: dto.assetIdentifier,
    mediaKind: kind,
    createdAt: createdAt,
    isAnimated: isAnimated,
  );
}

PresentationFileSize presentationFileSizeFromDto(
  pigeon.PresentationFileSizeDto dto,
) {
  return PresentationFileSize(
    assetIdentifier: dto.assetIdentifier,
    fileSizeBytes: dto.fileSizeBytes,
    fileSizeSemantics: fileSizeSemanticsFromPigeon(dto.fileSizeSemantics),
  );
}

AssetAvailability assetAvailabilityFromPigeon(
  pigeon.AssetAvailabilityDto value,
) {
  switch (value) {
    case pigeon.AssetAvailabilityDto.deviceLocal:
      return AssetAvailability.deviceLocal;
    case pigeon.AssetAvailabilityDto.iCloudNotDownloaded:
      return AssetAvailability.iCloudNotDownloaded;
    case pigeon.AssetAvailabilityDto.downloading:
      return AssetAvailability.downloading;
    case pigeon.AssetAvailabilityDto.unavailable:
      return AssetAvailability.unavailable;
  }
}

/// Maps Pigeon wire kinds into domain — Cap 11.2 opens album / smartAlbum.
/// Wire [pigeon.AssetSourceKind.other] still throws (no domain meaning).
AssetSourceKind assetSourceKindFromPigeon(pigeon.AssetSourceKind kind) {
  switch (kind) {
    case pigeon.AssetSourceKind.entireLibrary:
      return AssetSourceKind.entireLibrary;
    case pigeon.AssetSourceKind.mediaTypePhotos:
      return AssetSourceKind.mediaTypePhotos;
    case pigeon.AssetSourceKind.mediaTypeVideos:
      return AssetSourceKind.mediaTypeVideos;
    case pigeon.AssetSourceKind.album:
      return AssetSourceKind.album;
    case pigeon.AssetSourceKind.smartAlbum:
      return AssetSourceKind.smartAlbum;
    case pigeon.AssetSourceKind.other:
      throw StateError(
        'Unsupported AssetSourceKind for domain mapping: $kind',
      );
  }
}

AssetSourceAvailability assetSourceAvailabilityFromPigeon(
  pigeon.AssetSourceAvailabilityDto value,
) {
  switch (value) {
    case pigeon.AssetSourceAvailabilityDto.available:
      return AssetSourceAvailability.available;
    case pigeon.AssetSourceAvailabilityDto.empty:
      return AssetSourceAvailability.empty;
    case pigeon.AssetSourceAvailabilityDto.unavailable:
      return AssetSourceAvailability.unavailable;
    case pigeon.AssetSourceAvailabilityDto.unauthorized:
      return AssetSourceAvailability.unauthorized;
  }
}

AssetSource assetSourceFromDto(pigeon.AssetSourceDto dto) {
  final kind = assetSourceKindFromPigeon(dto.kind);
  final count = dto.estimatedCount;
  final isBuiltIn = kind == AssetSourceKind.entireLibrary ||
      kind == AssetSourceKind.mediaTypePhotos ||
      kind == AssetSourceKind.mediaTypeVideos;
  if (isBuiltIn && count == null) {
    throw StateError(
      'Built-in AssetSourceDto.estimatedCount must be present (ADR-013)',
    );
  }
  return AssetSource(
    kind: kind,
    id: dto.sourceIdentifier,
    displayName: dto.displayName,
    estimatedCount: count,
    availability: assetSourceAvailabilityFromPigeon(dto.availability),
    canAddContent: dto.canAddContent,
    collectionSubtype: dto.collectionSubtype,
  );
}

ResolvedSource resolvedSourceFromDto(pigeon.ResolvedSourceDto dto) {
  final availabilityById = <String, AssetAvailability>{};
  final ids = dto.assetIdentifiers;
  final availabilities = dto.assetAvailabilities;
  for (var i = 0; i < ids.length; i++) {
    if (i < availabilities.length) {
      availabilityById[ids[i]] = assetAvailabilityFromPigeon(availabilities[i]);
    }
  }
  return ResolvedSource(
    sourceId: dto.sourceIdentifier,
    assetIdentifiers: List<String>.unmodifiable(ids),
    assetAvailabilityById: availabilityById,
  );
}

LibraryAsset libraryAssetFromDto(pigeon.LibraryAssetDto dto) {
  DateTime? createdAt;
  final ms = dto.creationDateMs;
  if (ms != null) {
    createdAt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  }
  return LibraryAsset(
    id: dto.assetIdentifier,
    kind: libraryMediaKindFromPigeon(dto.mediaKind),
    availability: assetAvailabilityFromPigeon(dto.availability),
    createdAt: createdAt,
  );
}

LibraryTotals libraryTotalsFromDto(pigeon.LibraryTotalsDto dto) {
  return LibraryTotals(
    all: dto.all,
    photos: dto.photos,
    videos: dto.videos,
  );
}

LibraryPage libraryPageFromDto(pigeon.LibraryPageDto dto) {
  return LibraryPage(
    assets: dto.assets.map(libraryAssetFromDto).toList(growable: false),
    nextCursor: dto.nextCursor,
  );
}

/// Pigeon [PhotoLibraryApi] + [PhotoLibraryFlutterApi] adapter (ADR-009).
class PhotoLibraryGateway
    implements
        PhotosAuthorizationRepository,
        LibraryCatalogRepository,
        AssetSourceRepository,
        MediaDisplayRepository,
        PresentationMetadataRepository,
        AlbumMutationRepository,
        AlbumCoverRepository,
        AssetFavoriteRepository,
        AssetSoftDeleteRepository,
        AssetShareRepository,
        pigeon.PhotoLibraryFlutterApi {
  PhotoLibraryGateway({pigeon.PhotoLibraryApi? api})
      : _api = api ?? pigeon.PhotoLibraryApi() {
    pigeon.PhotoLibraryFlutterApi.setUp(this);
  }

  final pigeon.PhotoLibraryApi _api;
  final StreamController<int> _shareSheetDismissedController =
      StreamController<int>.broadcast();

  @override
  Stream<int> get shareSheetDismissedAtMs =>
      _shareSheetDismissedController.stream;

  /// Tear down FlutterApi + dismiss stream (tests / hot restart).
  void dispose() {
    pigeon.PhotoLibraryFlutterApi.setUp(null);
    if (!_shareSheetDismissedController.isClosed) {
      unawaited(_shareSheetDismissedController.close());
    }
  }

  @override
  void onShareSheetDismissed(int dismissedAtMs) {
    if (_shareSheetDismissedController.isClosed) {
      return;
    }
    _shareSheetDismissedController.add(dismissedAtMs);
  }

  @override
  Future<PhotosAccess> currentStatus() async {
    final status = await _api.authorizationStatus();
    return photosAccessFromAuthStatus(status);
  }

  @override
  Future<PhotosAccess> requestAccess() async {
    final status = await _api.requestAuthorization();
    return photosAccessFromAuthStatus(status);
  }

  @override
  Future<void> presentLimitedLibraryPicker() {
    return _api.presentLimitedLibraryPicker();
  }

  @override
  Future<LibraryTotals> totals() async {
    final dto = await _api.libraryTotals();
    return libraryTotalsFromDto(dto);
  }

  @override
  Future<LibraryPage> fetchPage({String? cursor, required int pageSize}) async {
    final dto = await _api.fetchLibraryPage(cursor, pageSize);
    return libraryPageFromDto(dto);
  }

  @override
  Future<List<AssetSource>> listAssetSources() async {
    final dtos = await _api.listAssetSources();
    return dtos.map(assetSourceFromDto).toList(growable: false);
  }

  @override
  Future<List<String>> smartAlbumsWithContent(
    List<String> albumIdentifiers,
  ) async {
    if (albumIdentifiers.isEmpty) {
      return const [];
    }
    return _api.smartAlbumsWithContent(albumIdentifiers);
  }

  @override
  Future<ResolvedSource> resolve(SourceReference reference) async {
    final dto = await _api.resolveSource(
      pigeon.SourceReferenceDto(
        sourceType: reference.kind.name,
        sourceIdentifier: reference.id,
      ),
    );
    return resolvedSourceFromDto(dto);
  }

  @override
  Future<Map<String, AssetAvailability>> getAssetAvailabilities(
    List<String> ids,
  ) async {
    if (ids.isEmpty) {
      return const {};
    }
    final dtos = await _api.getAssetAvailabilities(ids);
    final out = <String, AssetAvailability>{};
    for (var i = 0; i < ids.length; i++) {
      final dto = i < dtos.length
          ? dtos[i]
          : pigeon.AssetAvailabilityDto.unavailable;
      out[ids[i]] = assetAvailabilityFromPigeon(dto);
    }
    return out;
  }

  @override
  Future<DisplayAsset> requestDisplayAsset(String assetIdentifier) async {
    final dto = await _api.requestDisplayAsset(assetIdentifier);
    return DisplayAsset(
      assetIdentifier: dto.assetIdentifier,
      mediaKind: playbackMediaKindFromPigeon(dto.mediaKind),
      localFilePath: dto.localFilePath,
      pixelWidth: dto.pixelWidth,
      pixelHeight: dto.pixelHeight,
    );
  }

  @override
  Future<void> cancelDisplayAsset(String assetIdentifier) {
    return _api.cancelDisplayAsset(assetIdentifier);
  }

  @override
  Future<PlayableVideo> requestPlayableVideo(String assetIdentifier) async {
    final dto = await _api.requestPlayableVideo(assetIdentifier);
    return PlayableVideo(
      assetIdentifier: dto.assetIdentifier,
      durationSeconds: dto.durationSeconds,
    );
  }

  @override
  Future<void> cancelPlayableVideo(String assetIdentifier) {
    return _api.cancelPlayableVideo(assetIdentifier);
  }

  @override
  Future<DisplayAsset> requestPreview(String assetIdentifier) async {
    final dto = await _api.requestPreview(assetIdentifier);
    return DisplayAsset(
      assetIdentifier: dto.assetIdentifier,
      mediaKind: playbackMediaKindFromPigeon(dto.mediaKind),
      localFilePath: dto.localFilePath,
      pixelWidth: dto.pixelWidth,
      pixelHeight: dto.pixelHeight,
    );
  }

  @override
  Future<void> cancelPreview(String assetIdentifier) {
    return _api.cancelPreview(assetIdentifier);
  }

  @override
  Future<void> releasePreview(String assetIdentifier) {
    return _api.releasePreview(assetIdentifier);
  }

  @override
  Future<PresentationMetadata> requestPresentationMetadata(
    String assetIdentifier,
  ) async {
    final dto = await _api.requestPresentationMetadata(assetIdentifier);
    return presentationMetadataFromDto(dto);
  }

  @override
  Future<PresentationFileSize> requestPresentationFileSize(
    String assetIdentifier,
  ) async {
    final dto = await _api.requestPresentationFileSize(assetIdentifier);
    return presentationFileSizeFromDto(dto);
  }

  @override
  Future<String?> requestPresentationFileName(String assetIdentifier) {
    return _api.requestPresentationFileName(assetIdentifier);
  }

  @override
  Future<String> createAlbum(String name) => _api.createAlbum(name);

  @override
  Future<Uint8List?> requestCoverThumbnail(
    String albumIdentifier, {
    required int targetSizePx,
  }) async {
    final dto = await _api.requestAlbumCoverThumbnail(
      albumIdentifier,
      targetSizePx,
    );
    return dto.jpegBytes;
  }

  @override
  Future<Uint8List?> requestFavoritesSmartAlbumCoverThumbnail({
    required int targetSizePx,
  }) async {
    final dto =
        await _api.requestFavoritesSmartAlbumCoverThumbnail(targetSizePx);
    return dto.jpegBytes;
  }

  @override
  Future<void> addAssetToAlbum(
    String assetIdentifier,
    String albumIdentifier,
  ) =>
      _api.addAssetToAlbum(assetIdentifier, albumIdentifier);

  @override
  Future<bool> albumContainsAsset(
    String albumIdentifier,
    String assetIdentifier,
  ) =>
      _api.albumContainsAsset(albumIdentifier, assetIdentifier);

  @override
  Future<bool> requestFavoriteStatus(String assetIdentifier) async {
    final dto = await _api.requestAssetFavoriteStatus(assetIdentifier);
    return dto.isFavorite;
  }

  @override
  Future<void> setFavorite(
    String assetIdentifier, {
    required bool favorite,
  }) =>
      _api.setAssetFavorite(assetIdentifier, favorite);

  @override
  Future<void> softDeleteAsset(String assetIdentifier) =>
      _api.softDeleteAsset(assetIdentifier);

  @override
  Future<void> presentShareSheet(String assetIdentifier) =>
      _api.presentShareSheet(assetIdentifier);
}
