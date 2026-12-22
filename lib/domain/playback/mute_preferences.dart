/// Cap 36 — persisted Mute preference. Default is unmuted.
abstract class MutePreferences {
  /// Returns the saved Mute value, or false when nothing is saved or the
  /// read fails.
  Future<bool> isMuted();

  Future<void> setMuted(bool muted);
}
