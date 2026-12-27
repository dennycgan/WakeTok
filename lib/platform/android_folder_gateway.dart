import 'dart:typed_data';

import 'package:waketok/domain/source/android_folder_repository.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart'
    as pigeon;

/// Protocol adapter between [AndroidFolderRepository] and Pigeon's
/// [pigeon.AndroidFolderApi].
///
/// Performs DTO conversion only; product rules live in the domain layer and
/// platform errors propagate unchanged.
class AndroidFolderGateway implements AndroidFolderRepository {
  AndroidFolderGateway({pigeon.AndroidFolderApi? api})
      : _api = api ?? pigeon.AndroidFolderApi();

  final pigeon.AndroidFolderApi _api;

  @override
  Future<AndroidFolderCatalog> listFolders({
    AndroidVideoMatch? videoMatch,
  }) async {
    final dto = await _api.listFolders(
      videoMatch == null ? null : _toVideoMatchDto(videoMatch),
    );
    return AndroidFolderCatalog(
      libraryState: dto.libraryState,
      photoCount: dto.photoCount,
      videoCount: dto.videoCount,
      volumeNames: List<String>.unmodifiable(dto.volumeNames),
      folders: List<AndroidFolder>.unmodifiable(
        dto.folders.map(_fromFolderDto),
      ),
      newestVideo:
          dto.newestVideo == null ? null : _fromCoverDto(dto.newestVideo!),
      matchedVideoCount: dto.matchedVideoCount,
      newestMatchedVideo: dto.newestMatchedVideo == null
          ? null
          : _fromCoverDto(dto.newestMatchedVideo!),
    );
  }

  @override
  Future<List<String>> resolveFolders(
    List<String> folderIdentifiers, {
    AndroidVideoMatch? videoMatch,
  }) {
    return _api.resolveFolders(
      folderIdentifiers,
      videoMatch == null ? null : _toVideoMatchDto(videoMatch),
    );
  }

  @override
  Future<Uint8List?> requestCover(
    String assetIdentifier, {
    required int targetSizePx,
  }) {
    return _api.requestCover(assetIdentifier, targetSizePx);
  }

  @override
  Future<String> libraryState() {
    return _api.libraryState();
  }

  static pigeon.AndroidVideoMatchDto _toVideoMatchDto(
    AndroidVideoMatch match,
  ) {
    return pigeon.AndroidVideoMatchDto(
      relativePath: match.relativePath,
      fileNamePattern: match.fileNamePattern,
    );
  }

  static AndroidCover _fromCoverDto(pigeon.AndroidCoverDto dto) {
    return AndroidCover(
      assetIdentifier: dto.assetIdentifier,
      rank: dto.rank,
    );
  }

  static AndroidFolder _fromFolderDto(pigeon.AndroidFolderDto dto) {
    return AndroidFolder(
      folderIdentifier: dto.folderIdentifier,
      volumeName: dto.volumeName,
      onRemovableVolume: dto.onRemovableVolume,
      displayName: dto.displayName,
      relativePath: dto.relativePath,
      itemCount: dto.itemCount,
      cover: _fromCoverDto(dto.cover),
    );
  }
}
