import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/domain/library/android_move_repository.dart';

/// Optional Android move surface (Cap A5.2).
///
/// `null` (default): Cap 19 Add to Album behaviour, including iOS.
/// Non-null (Android composition root): Move to Album panel.
final androidMoveRepositoryProvider = Provider<AndroidMoveRepository?>(
  (ref) => null,
);
