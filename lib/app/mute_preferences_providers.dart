import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/domain/playback/mute_preferences.dart';

/// Bound at the composition root to [MutePreferencesStore] (Cap 36).
///
/// The default keeps Mute in memory only, so widget tests that do not
/// override storage still work.
final mutePreferencesProvider = Provider<MutePreferences>(
  (ref) => _InMemoryMutePreferences(),
);

/// Saved Mute value read before `runApp`, so the first video sees it.
final initialMuteProvider = Provider<bool>((ref) => false);

class _InMemoryMutePreferences implements MutePreferences {
  bool _muted = false;

  @override
  Future<bool> isMuted() async => _muted;

  @override
  Future<void> setMuted(bool muted) async {
    _muted = muted;
  }
}
