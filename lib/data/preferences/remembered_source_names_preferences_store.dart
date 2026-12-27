import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/domain/source/remembered_source_names_store.dart';

/// SharedPreferences-backed JSON store for [RememberedSourceNamesStore].
///
/// Corrupt or unrecognised stored values are treated as empty without
/// throwing. Folder names are never written to logs.
class RememberedSourceNamesPreferencesStore
    implements RememberedSourceNamesStore {
  RememberedSourceNamesPreferencesStore({SharedPreferences? preferences})
      : _preferences = preferences;

  static const storageKey = 'waketok.androidFolderSources.rememberedNames';

  SharedPreferences? _preferences;

  Future<SharedPreferences> _prefs() async {
    return _preferences ??= await SharedPreferences.getInstance();
  }

  @override
  Future<Map<String, RememberedSourceName>> loadAll() async {
    final prefs = await _prefs();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return const <String, RememberedSourceName>{};
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const <String, RememberedSourceName>{};
    }

    if (decoded is! List<Object?>) {
      return const <String, RememberedSourceName>{};
    }

    final result = <String, RememberedSourceName>{};
    for (final item in decoded) {
      final parsed = _fromJson(item);
      if (parsed == null) {
        return const <String, RememberedSourceName>{};
      }
      result[parsed.sourceId] = parsed;
    }
    return result;
  }

  @override
  Future<void> saveAll(Map<String, RememberedSourceName> entries) async {
    final prefs = await _prefs();
    final payload = <Map<String, Object?>>[
      for (final entry in entries.values) _toJson(entry),
    ];
    await prefs.setString(storageKey, jsonEncode(payload));
  }

  static Map<String, Object?> _toJson(RememberedSourceName entry) {
    return <String, Object?>{
      'sourceId': entry.sourceId,
      'displayName': entry.displayName,
      'parentFolderName': entry.parentFolderName,
      'isVolumeRoot': entry.isVolumeRoot,
      'volumeName': entry.volumeName,
      'onRemovableVolume': entry.onRemovableVolume,
    };
  }

  static RememberedSourceName? _fromJson(Object? item) {
    if (item is! Map<Object?, Object?>) {
      return null;
    }
    final sourceId = item['sourceId'];
    final displayName = item['displayName'];
    final rawParent = item['parentFolderName'];
    final isVolumeRoot = item['isVolumeRoot'];
    final volumeName = item['volumeName'];
    final onRemovableVolume = item['onRemovableVolume'];

    if (sourceId is! String ||
        sourceId.isEmpty ||
        displayName is! String ||
        isVolumeRoot is! bool ||
        volumeName is! String ||
        onRemovableVolume is! bool) {
      return null;
    }

    final parentFolderName =
        rawParent is String && rawParent.isNotEmpty ? rawParent : null;

    return RememberedSourceName(
      sourceId: sourceId,
      displayName: displayName,
      parentFolderName: parentFolderName,
      isVolumeRoot: isVolumeRoot,
      volumeName: volumeName,
      onRemovableVolume: onRemovableVolume,
    );
  }
}
