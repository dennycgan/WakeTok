import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/domain/listen/listen_repository.dart';

/// Bound at composition root ([main.dart]). Features must not construct gateways.
final listenRepositoryProvider = Provider<ListenRepository>((ref) {
  throw StateError(
    'listenRepositoryProvider must be overridden at the composition root',
  );
});
