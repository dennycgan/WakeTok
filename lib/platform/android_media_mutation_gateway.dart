import 'package:waketok/domain/presentation/presentation_file_path.dart';
import 'package:waketok/domain/presentation/presentation_file_path_repository.dart';
import 'package:waketok/platform/generated/waketok_platform_apis.g.dart'
    as pigeon;

/// Protocol adapter for [pigeon.AndroidMediaMutationApi].
///
/// Cap A5.1 implements [filePath] only. Move, delete and progress wiring land
/// in later Cap A5 steps; this class does not stub them.
class AndroidMediaMutationGateway implements PresentationFilePathRepository {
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
}
