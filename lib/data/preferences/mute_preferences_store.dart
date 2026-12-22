import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/domain/playback/mute_preferences.dart';

/// SharedPreferences store for the Cap 36 Mute preference.
class MutePreferencesStore implements MutePreferences {
  MutePreferencesStore({SharedPreferences? preferences})
      : _preferences = preferences;

  static const mutedKey = 'waketok.cap36.muted';

  SharedPreferences? _preferences;
  Future<void> _writeChain = Future<void>.value();

  Future<SharedPreferences> _prefs() async {
    return _preferences ??= await SharedPreferences.getInstance();
  }

  @override
  Future<bool> isMuted() async {
    try {
      final prefs = await _prefs();
      return prefs.getBool(mutedKey) ?? false;
    } catch (_) {
      // Failed read is treated as unmuted and must not block launch.
      return false;
    }
  }

  @override
  Future<void> setMuted(bool muted) {
    // Keep writes in call order so a rapid toggle stores the latest value.
    final write = _writeChain.then((_) async {
      try {
        final prefs = await _prefs();
        await prefs.setBool(mutedKey, muted);
      } catch (_) {
        // A failed write leaves the in-memory Mute state unchanged.
      }
    });
    _writeChain = write;
    return write;
  }
}
