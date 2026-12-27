import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/domain/source/remembered_album_names_store.dart';

/// SharedPreferences-backed JSON store for [RememberedAlbumNamesStore].
///
/// Corrupt or unrecognised stored values are treated as empty without
/// throwing. Album names are never written to logs.
class RememberedAlbumNamesPreferencesStore
    implements RememberedAlbumNamesStore {
  RememberedAlbumNamesPreferencesStore({SharedPreferences? preferences})
      : _preferences = preferences;

  static const storageKey = 'waketok.iosAlbumSources.rememberedNames';

  SharedPreferences? _preferences;

  Future<SharedPreferences> _prefs() async {
    return _preferences ??= await SharedPreferences.getInstance();
  }

  @override
  Future<Map<String, String>> loadAll() async {
    final prefs = await _prefs();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return const <String, String>{};
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const <String, String>{};
    }

    if (decoded is! Map<Object?, Object?>) {
      return const <String, String>{};
    }

    final result = <String, String>{};
    for (final entry in decoded.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String ||
          key.isEmpty ||
          value is! String ||
          value.isEmpty) {
        return const <String, String>{};
      }
      result[key] = value;
    }
    return result;
  }

  @override
  Future<void> saveAll(Map<String, String> entries) async {
    final prefs = await _prefs();
    final payload = <String, String>{
      for (final entry in entries.entries)
        if (entry.key.isNotEmpty && entry.value.isNotEmpty)
          entry.key: entry.value,
    };
    await prefs.setString(storageKey, jsonEncode(payload));
  }
}
