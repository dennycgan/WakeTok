import 'dart:async';

import 'package:waketok/domain/presentation/file_size_semantics.dart';
import 'package:waketok/domain/presentation/presentation_media_kind.dart';
import 'package:waketok/domain/presentation/presentation_metadata.dart';
import 'package:waketok/domain/presentation/presentation_metadata_repository.dart';

/// Test double for Cap 8.5 Overlay wiring.
class FakePresentationMetadataRepository
    implements PresentationMetadataRepository {
  FakePresentationMetadataRepository({
    this.basicsDelay = Duration.zero,
    this.sizeDelay = Duration.zero,
    this.basicsGate,
    this.sizeGate,
    this.hangOnSizeCall,
    Map<String, PresentationMetadata>? basicsById,
    Map<String, PresentationFileSize>? sizeById,
    Map<String, List<PresentationFileSize>>? sizeSequenceById,
    this.fileNameById,
    this.fileNameGate,
    this.fileNameError,
    this.basicsError,
    this.defaultFileName = 'IMG_8285',
  }) : basicsById = basicsById ?? {},
       sizeById = sizeById ?? {},
       sizeSequenceById = sizeSequenceById ?? {};

  /// Cap A5.2: when set, [requestPresentationMetadata] throws this.
  /// Mutable so widget tests can clear it before Retry.
  Object? basicsError;

  /// Cap 37: per-asset file name. A present key with null means unavailable.
  /// Assets absent from the map return [defaultFileName].
  final Map<String, String?>? fileNameById;

  /// Cap 37: holds [requestPresentationFileName] until completed.
  final Completer<void>? fileNameGate;

  /// Cap 37: when set, [requestPresentationFileName] throws this.
  final Object? fileNameError;

  /// Default non-empty name so existing "—" assertions keep one match.
  final String? defaultFileName;

  int fileNameCalls = 0;
  final List<String> fileNameRequestedIds = <String>[];

  Duration basicsDelay;
  Duration sizeDelay;
  final Map<String, PresentationMetadata> basicsById;
  final Map<String, PresentationFileSize> sizeById;
  final Map<String, List<PresentationFileSize>> sizeSequenceById;

  /// Optional hang gate (never complete to prove display is not blocked).
  Completer<void>? basicsGate;
  Completer<void>? sizeGate;

  /// When set, [sizeGate] applies only to this 1-based [sizeCalls] index.
  int? hangOnSizeCall;

  int basicsCalls = 0;
  int sizeCalls = 0;
  final Map<String, int> sizeCallsById = <String, int>{};

  @override
  Future<PresentationMetadata> requestPresentationMetadata(
    String assetIdentifier,
  ) async {
    basicsCalls += 1;
    final gate = basicsGate;
    if (gate != null) {
      await gate.future;
    }
    if (basicsDelay > Duration.zero) {
      await Future<void>.delayed(basicsDelay);
    }
    final error = basicsError;
    if (error != null) {
      throw error;
    }
    return basicsById[assetIdentifier] ??
        PresentationMetadata(
          assetIdentifier: assetIdentifier,
          mediaKind: PresentationMediaKind.image,
          createdAt: DateTime.utc(2024, 6, 1, 12),
        );
  }

  @override
  Future<PresentationFileSize> requestPresentationFileSize(
    String assetIdentifier,
  ) async {
    sizeCalls += 1;
    sizeCallsById[assetIdentifier] = (sizeCallsById[assetIdentifier] ?? 0) + 1;
    final hangIndex = hangOnSizeCall;
    if (hangIndex != null) {
      if (sizeCalls == hangIndex) {
        final gate = sizeGate;
        if (gate != null) {
          await gate.future;
        }
      }
    } else {
      final gate = sizeGate;
      if (gate != null) {
        await gate.future;
      }
    }
    if (sizeDelay > Duration.zero) {
      await Future<void>.delayed(sizeDelay);
    }
    final sequence = sizeSequenceById[assetIdentifier];
    if (sequence != null && sequence.isNotEmpty) {
      final i = sizeCallsById[assetIdentifier]! - 1;
      return sequence[i < sequence.length ? i : sequence.length - 1];
    }
    return sizeById[assetIdentifier] ??
        PresentationFileSize(
          assetIdentifier: assetIdentifier,
          fileSizeBytes: 2048,
          fileSizeSemantics: FileSizeSemantics.currentImageRepresentation,
        );
  }

  @override
  Future<String?> requestPresentationFileName(String assetIdentifier) async {
    fileNameCalls += 1;
    fileNameRequestedIds.add(assetIdentifier);
    final gate = fileNameGate;
    if (gate != null) {
      await gate.future;
    }
    final error = fileNameError;
    if (error != null) {
      throw error;
    }
    final byId = fileNameById;
    if (byId != null && byId.containsKey(assetIdentifier)) {
      return byId[assetIdentifier];
    }
    return defaultFileName;
  }
}
