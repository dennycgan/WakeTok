import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/data/preferences/remembered_source_names_preferences_store.dart';
import 'package:waketok/domain/source/remembered_source_names_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RememberedSourceNamesPreferencesStore', () {
    test('saves and loads entries with all fields preserved', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = RememberedSourceNamesPreferencesStore(preferences: prefs);

      expect(await store.loadAll(), isEmpty);

      const entries = <String, RememberedSourceName>{
        'external_primary:1': RememberedSourceName(
          sourceId: 'external_primary:1',
          displayName: 'Trips',
          parentPathLabel: 'Pictures',
          isVolumeRoot: false,
          volumeName: 'external_primary',
          onRemovableVolume: false,
        ),
        'sd_vol:0': RememberedSourceName(
          sourceId: 'sd_vol:0',
          displayName: '',
          parentPathLabel: null,
          isVolumeRoot: true,
          volumeName: 'sd_vol',
          onRemovableVolume: true,
        ),
      };

      await store.saveAll(entries);
      final reloaded = await store.loadAll();
      expect(reloaded, entries);
    });

    test('preserves special characters and Unicode across JSON round-trip',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = RememberedSourceNamesPreferencesStore(preferences: prefs);

      const unicodeName = 'Caf\u00e9 \u03a9 \u65c5\u884c \u{1F4F7} "A/B\\C|D:E"';
      const entry = RememberedSourceName(
        sourceId: 'sd_vol:42',
        displayName: unicodeName,
        parentPathLabel: '2026/\u00c9t\u00e9',
        isVolumeRoot: false,
        volumeName: 'sd_vol',
        onRemovableVolume: true,
      );

      await store.saveAll(<String, RememberedSourceName>{entry.sourceId: entry});
      final reloaded = await store.loadAll();
      expect(reloaded[entry.sourceId], entry);
    });

    test('returns empty map without throwing for corrupt or invalid JSON',
        () async {
      for (final raw in <String>[
        '{not-json',
        '{"wrong": "root"}',
        '42',
        '[{"sourceId": 123, "displayName": "Bad"}]',
        '[{"sourceId": "", "displayName": "EmptyId", "parentPathLabel": null, "isVolumeRoot": false, "volumeName": "v", "onRemovableVolume": false}]',
      ]) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          RememberedSourceNamesPreferencesStore.storageKey: raw,
        });
        final prefs = await SharedPreferences.getInstance();
        final store = RememberedSourceNamesPreferencesStore(preferences: prefs);

        expect(await store.loadAll(), isEmpty, reason: 'input: $raw');
      }
    });
  });
}
