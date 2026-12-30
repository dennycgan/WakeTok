import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/library/android_move_repository.dart';
import 'package:waketok/domain/library/move_target_albums.dart';
import 'package:waketok/domain/library/still_in_library.dart';
import 'package:waketok/domain/presentation/presentation_media_kind.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/features/library_smoke/android_move_providers.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';

enum Cap19MovePickerPhase { loading, loaded, empty, listError }

enum Cap19MoveOutcome {
  success,
  successRenamed,
  cancelled,
  missing,
  failed,

  /// A second tap while a move (including the pre-check) is already running.
  ignored,
}

class Cap19MovePickerState {
  const Cap19MovePickerState({
    this.phase = Cap19MovePickerPhase.loading,
    this.albums = const <AssetSource>[],
    this.currentFolderId,
    this.mediaKind,
    this.movingFolderId,
  });

  final Cap19MovePickerPhase phase;
  final List<AssetSource> albums;
  final String? currentFolderId;
  final PresentationMediaKind? mediaKind;
  final String? movingFolderId;

  bool get isMoving => movingFolderId != null;

  bool get isVideo => mediaKind == PresentationMediaKind.video;

  Cap19MovePickerState copyWith({
    Cap19MovePickerPhase? phase,
    List<AssetSource>? albums,
    String? currentFolderId,
    PresentationMediaKind? mediaKind,
    String? movingFolderId,
    bool clearMovingFolderId = false,
  }) {
    return Cap19MovePickerState(
      phase: phase ?? this.phase,
      albums: albums ?? this.albums,
      currentFolderId: currentFolderId ?? this.currentFolderId,
      mediaKind: mediaKind ?? this.mediaKind,
      movingFolderId:
          clearMovingFolderId ? null : movingFolderId ?? this.movingFolderId,
    );
  }
}

final cap19MovePickerProvider =
    NotifierProvider<Cap19MovePickerNotifier, Cap19MovePickerState>(
  Cap19MovePickerNotifier.new,
);

class Cap19MovePickerNotifier extends Notifier<Cap19MovePickerState> {
  int _loadGeneration = 0;
  String? _lockedAssetId;

  @override
  Cap19MovePickerState build() => const Cap19MovePickerState();

  /// Binds the asset id locked when the panel open function ran.
  void bindLockedAsset(String assetId) {
    _lockedAssetId = assetId;
  }

  String? get lockedAssetId => _lockedAssetId;

  Future<void> loadTargets() async {
    final lockedId = _lockedAssetId;
    if (lockedId == null || lockedId.isEmpty) {
      state = const Cap19MovePickerState(phase: Cap19MovePickerPhase.listError);
      return;
    }

    final gen = ++_loadGeneration;
    state = const Cap19MovePickerState();

    final moveRepo = ref.read(androidMoveRepositoryProvider);
    if (moveRepo == null) {
      state = const Cap19MovePickerState(phase: Cap19MovePickerPhase.listError);
      return;
    }

    try {
      final meta = await ref
          .read(presentationMetadataRepositoryProvider)
          .requestPresentationMetadata(lockedId);
      if (gen != _loadGeneration) {
        return;
      }
      if (meta.mediaKind == PresentationMediaKind.unknown) {
        state = const Cap19MovePickerState(
          phase: Cap19MovePickerPhase.listError,
        );
        return;
      }

      final targets = await moveRepo.listMoveTargets(lockedId);
      if (gen != _loadGeneration) {
        return;
      }

      final sources =
          await ref.read(assetSourceRepositoryProvider).listAssetSources();
      if (gen != _loadGeneration) {
        return;
      }

      final albums = filterMoveTargetAlbums(
        sources: sources,
        folderIdentifiers: targets.folderIdentifiers,
        currentFolderIdentifier: targets.currentFolderIdentifier,
      );
      final currentId = targets.currentFolderIdentifier;
      if (!hasMoveDestinationOtherThanCurrent(
        albums: albums,
        currentFolderId: currentId,
      )) {
        state = Cap19MovePickerState(
          phase: Cap19MovePickerPhase.empty,
          mediaKind: meta.mediaKind,
          currentFolderId: currentId,
        );
        return;
      }

      state = Cap19MovePickerState(
        phase: Cap19MovePickerPhase.loaded,
        albums: albums,
        currentFolderId: currentId,
        mediaKind: meta.mediaKind,
      );
    } catch (_) {
      if (gen != _loadGeneration) {
        return;
      }
      state = const Cap19MovePickerState(phase: Cap19MovePickerPhase.listError);
    }
  }

  /// Runs the still-in-library check and host move for [folderId].
  ///
  /// Busy from the first moment of the tap (including the check).
  Future<({Cap19MoveOutcome outcome, AndroidMoveResult? result})> moveToFolder(
    String folderId,
  ) async {
    final lockedId = _lockedAssetId;
    final moveRepo = ref.read(androidMoveRepositoryProvider);
    if (state.isMoving) {
      return (outcome: Cap19MoveOutcome.ignored, result: null);
    }
    if (lockedId == null || lockedId.isEmpty || moveRepo == null) {
      return (outcome: Cap19MoveOutcome.failed, result: null);
    }

    state = state.copyWith(movingFolderId: folderId);
    try {
      final map = await ref
          .read(assetSourceRepositoryProvider)
          .getAssetAvailabilities([lockedId]);
      final availability = map[lockedId];
      if (availability == null || !isAssetStillInLibrary(availability)) {
        return (outcome: Cap19MoveOutcome.missing, result: null);
      }

      final result = await moveRepo.moveAsset(lockedId, folderId);
      final renamed = result.newDisplayName != null &&
          result.newDisplayName!.isNotEmpty;
      final Cap19MoveOutcome outcome = renamed
          ? Cap19MoveOutcome.successRenamed
          : Cap19MoveOutcome.success;
      return (outcome: outcome, result: result);
    } on PlatformException catch (error) {
      if (error.code == AppError.operationCancelled.name) {
        return (outcome: Cap19MoveOutcome.cancelled, result: null);
      }
      return (outcome: Cap19MoveOutcome.failed, result: null);
    } catch (_) {
      // Availability probe failure and any other unexpected error.
      return (outcome: Cap19MoveOutcome.failed, result: null);
    } finally {
      if (state.movingFolderId == folderId) {
        state = state.copyWith(clearMovingFolderId: true);
      }
    }
  }
}
