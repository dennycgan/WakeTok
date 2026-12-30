import 'dart:async';

import 'package:flutter/services.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/library/android_move_repository.dart';

/// Test double for [AndroidMoveRepository] (Cap A5.2).
class FakeAndroidMoveRepository implements AndroidMoveRepository {
  FakeAndroidMoveRepository({
    this.currentFolderIdentifier,
    this.folderIdentifiers = const <String>[],
    this.moveResult,
    this.listException,
    this.moveException,
    this.listGate,
    this.moveGate,
    this.listDelay = Duration.zero,
    this.moveDelay = Duration.zero,
  });

  String? currentFolderIdentifier;
  List<String> folderIdentifiers;
  AndroidMoveResult? moveResult;
  Object? listException;
  Object? moveException;
  Completer<void>? listGate;
  Completer<void>? moveGate;
  Duration listDelay;
  Duration moveDelay;

  int listCalls = 0;
  int moveCalls = 0;
  final List<String> listRequestedIds = <String>[];
  final List<({String assetId, String folderId})> moveHistory =
      <({String assetId, String folderId})>[];

  @override
  Future<AndroidMoveTargets> listMoveTargets(String assetIdentifier) async {
    listCalls += 1;
    listRequestedIds.add(assetIdentifier);
    // Snapshot before awaiting so a late completion still returns what this
    // call observed when it started (Cap A5.2 stale-load tests).
    final snapshot = AndroidMoveTargets(
      currentFolderIdentifier: currentFolderIdentifier,
      folderIdentifiers: List<String>.from(folderIdentifiers),
    );
    final gate = listGate;
    if (gate != null) {
      await gate.future;
    }
    if (listDelay > Duration.zero) {
      await Future<void>.delayed(listDelay);
    }
    final thrown = listException;
    if (thrown != null) {
      throw thrown;
    }
    return snapshot;
  }

  @override
  Future<AndroidMoveResult> moveAsset(
    String assetIdentifier,
    String folderIdentifier,
  ) async {
    moveCalls += 1;
    moveHistory.add((assetId: assetIdentifier, folderId: folderIdentifier));
    final gate = moveGate;
    if (gate != null) {
      await gate.future;
    }
    if (moveDelay > Duration.zero) {
      await Future<void>.delayed(moveDelay);
    }
    final thrown = moveException;
    if (thrown != null) {
      throw thrown;
    }
    return moveResult ??
        AndroidMoveResult(assetIdentifier: assetIdentifier);
  }

  static PlatformException cancelled() => PlatformException(
        code: AppError.operationCancelled.name,
        message: 'cancelled',
      );

  static PlatformException unknown() => PlatformException(
        code: AppError.unknown.name,
        message: 'failed',
      );
}
