import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/domain/library/android_delete_repository.dart';

/// Optional Android permanent-delete surface (Cap A5.3).
///
/// `null` (default): Cap 24 soft-delete behaviour, including iOS.
/// Non-null (Android composition root): permanent delete with in-app confirm.
final androidDeleteRepositoryProvider = Provider<AndroidDeleteRepository?>(
  (ref) => null,
);
