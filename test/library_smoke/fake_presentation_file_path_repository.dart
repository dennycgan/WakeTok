import 'dart:async';

import 'package:waketok/domain/presentation/presentation_file_path.dart';
import 'package:waketok/domain/presentation/presentation_file_path_repository.dart';

/// Test double for [PresentationFilePathRepository].
class FakePresentationFilePathRepository
    implements PresentationFilePathRepository {
  FakePresentationFilePathRepository({
    this.path = const PresentationFilePath(
      onRemovableVolume: false,
      relativePath: 'DCIM/Camera/',
    ),
    this.filePathGate,
    this.throwOnRequest = false,
  });

  PresentationFilePath path;
  Completer<void>? filePathGate;
  bool throwOnRequest;
  int requestCount = 0;
  String? lastAssetIdentifier;

  @override
  Future<PresentationFilePath> requestPresentationFilePath(
    String assetIdentifier,
  ) async {
    requestCount += 1;
    lastAssetIdentifier = assetIdentifier;
    final gate = filePathGate;
    if (gate != null) {
      await gate.future;
    }
    if (throwOnRequest) {
      throw StateError('fake file path failure');
    }
    return path;
  }
}
