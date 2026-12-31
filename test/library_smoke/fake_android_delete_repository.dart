import 'dart:async';

import 'package:flutter/services.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/library/android_delete_repository.dart';

/// Test double for [AndroidDeleteRepository] (Cap A5.3).
class FakeAndroidDeleteRepository implements AndroidDeleteRepository {
  FakeAndroidDeleteRepository({
    this.exception,
    this.gate,
    this.delay = Duration.zero,
  });

  Object? exception;
  Completer<void>? gate;
  Duration delay;

  int callCount = 0;
  final List<String> requestedIds = <String>[];

  @override
  Future<void> deleteAsset(String assetIdentifier) async {
    callCount += 1;
    requestedIds.add(assetIdentifier);
    final hold = gate;
    if (hold != null) {
      await hold.future;
    }
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final thrown = exception;
    if (thrown != null) {
      throw thrown;
    }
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
