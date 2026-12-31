import 'package:flutter/services.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/library/android_delete_repository.dart';
import 'package:waketok/domain/library/android_move_repository.dart';
import 'package:waketok/domain/presentation/presentation_file_path.dart';
import 'package:waketok/domain/presentation/presentation_file_path_repository.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart'
    as pigeon;

/// Protocol adapter for [pigeon.AndroidMediaMutationApi].
///
/// Cap A5.1: [filePath]. Cap A5.2: [listMoveTargets] / [moveAsset]. Cap A5.3:
/// [deleteAsset]. Cancel and interrupted-move wiring land in later Cap A5
/// steps.
class AndroidMediaMutationGateway
    implements
        PresentationFilePathRepository,
        AndroidMoveRepository,
        AndroidDeleteRepository {
  AndroidMediaMutationGateway({pigeon.AndroidMediaMutationApi? api})
      : _api = api ?? pigeon.AndroidMediaMutationApi();

  final pigeon.AndroidMediaMutationApi _api;

  @override
  Future<PresentationFilePath> requestPresentationFilePath(
    String assetIdentifier,
  ) async {
    final dto = await _api.filePath(assetIdentifier);
    return PresentationFilePath(
      onRemovableVolume: dto.onRemovableVolume,
      relativePath: dto.relativePath,
    );
  }

  @override
  Future<AndroidMoveTargets> listMoveTargets(String assetIdentifier) async {
    final dto = await _api.listMoveTargets(assetIdentifier);
    return AndroidMoveTargets(
      currentFolderIdentifier: dto.currentFolderIdentifier,
      folderIdentifiers: List<String>.from(dto.folderIdentifiers),
    );
  }

  @override
  Future<AndroidMoveResult> moveAsset(
    String assetIdentifier,
    String folderIdentifier,
  ) async {
    final dto = await _api.moveAsset(assetIdentifier, folderIdentifier);
    // Cap A5.2 same-storage move never yields keptBoth; treat as unknown until
    // A5.4 wires the copy path.
    if (dto.outcome == pigeon.AndroidMoveOutcome.keptBoth) {
      throw PlatformException(
        code: AppError.unknown.name,
        message: 'keptBoth is not used for same-storage moves',
      );
    }
    return AndroidMoveResult(
      assetIdentifier: dto.assetIdentifier,
      newDisplayName: dto.newDisplayName,
    );
  }

  @override
  Future<void> deleteAsset(String assetIdentifier) =>
      _api.deleteAsset(assetIdentifier);
}
