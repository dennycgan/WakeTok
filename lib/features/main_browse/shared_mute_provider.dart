import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/mute_preferences_providers.dart';

/// Cap 9.6 / ADR-019 / Cap 36: shared Mute preference (default unmuted).
///
/// Source of truth for Feed video + Live apply. The saved value is loaded
/// before launch through [initialMuteProvider], and changes are persisted
/// through [mutePreferencesProvider].
final sharedMuteProvider = NotifierProvider<SharedMuteNotifier, bool>(
  SharedMuteNotifier.new,
);

class SharedMuteNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(initialMuteProvider);

  void setMuted(bool muted) {
    state = muted;
    unawaited(ref.read(mutePreferencesProvider).setMuted(muted));
  }

  void toggle() => setMuted(!state);
}
