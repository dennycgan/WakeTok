import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/data/preferences/remembered_source_names_preferences_store.dart';
import 'package:waketok/domain/source/remembered_source_names_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RememberedSourceNamesPreferencesStore', () {
    test('saves and loads entries with all fields including parentFolderName preserved',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = RememberedSourceNamesPreferencesStore(preferences: prefs);

      expect(await store.loadAll(), isEmpty);

      const entries = <String, RememberedSourceName>{
        'external_primary:1': RememberedSourceName(
          sourceId: 'external_primary:1',
          displayName: 'Trips',
          parentFolderName: 'Pictures',
          isVolumeRoot: false,
          volumeName: 'external_primary',
          onRemovableVolume: false,
        ),
        'sd_vol:0': RememberedSourceName(
          sourceId: 'sd_vol:0',
          displayName: '',
          parentFolderName: null,
          isVolumeRoot: true,
          volumeName: 'sd_vol',
          onRemovableVolume: true,
        ),
      };

      await store.saveAll(entries);
      final reloaded = await store.loadAll();
      expect(reloaded, entries);
    });

    test(
      'loads entries without parentFolderName, with legacy parentPathLabel, or with wrong parentFolderName type without dropping them',
      () async {
        const legacyJson = '['
            '{"sourceId": "external_primary:1", "displayName": "NoKey", "isVolumeRoot": false, "volumeName": "external_primary", "onRemovableVolume": false},'
            '{"sourceId": "external_primary:2", "displayName": "LegacyParent", "parentPathLabel": "Pictures", "isVolumeRoot": false, "volumeName": "external_primary", "onRemovableVolume": false},'
            '{"sourceId": "sd_vol:3", "displayName": "WrongTypeInt", "parentFolderName": 123, "isVolumeRoot": false, "volumeName": "sd_vol", "onRemovableVolume": true},'
            '{"sourceId": "sd_vol:4", "displayName": "WrongTypeList", "parentFolderName": ["A"], "isVolumeRoot": false, "volumeName": "sd_vol", "onRemovableVolume": true}'
            ']';
        SharedPreferences.setMockInitialValues(<String, Object>{
          RememberedSourceNamesPreferencesStore.storageKey: legacyJson,
        });
        final prefs = await SharedPreferences.getInstance();
        final store = RememberedSourceNamesPreferencesStore(preferences: prefs);

        final loaded = await store.loadAll();
        expect(loaded, const <String, RememberedSourceName>{
          'external_primary:1': RememberedSourceName(
            sourceId: 'external_primary:1',
            displayName: 'NoKey',
            parentFolderName: null,
            isVolumeRoot: false,
            volumeName: 'external_primary',
            onRemovableVolume: false,
          ),
          'external_primary:2': RememberedSourceName(
            sourceId: 'external_primary:2',
            displayName: 'LegacyParent',
            parentFolderName: null,
            isVolumeRoot: false,
            volumeName: 'external_primary',
            onRemovableVolume: false,
          ),
          'sd_vol:3': RememberedSourceName(
            sourceId: 'sd_vol:3',
            displayName: 'WrongTypeInt',
            parentFolderName: null,
            isVolumeRoot: false,
            volumeName: 'sd_vol',
            onRemovableVolume: true,
          ),
          'sd_vol:4': RememberedSourceName(
            sourceId: 'sd_vol:4',
            displayName: 'WrongTypeList',
            parentFolderName: null,
            isVolumeRoot: false,
            volumeName: 'sd_vol',
            onRemovableVolume: true,
          ),
        });
      },
    );

    test('preserves special characters and Unicode across JSON round-trip',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = RememberedSourceNamesPreferencesStore(preferences: prefs);

      const unicodeName = 'Caf\u00e9 \u03a9 \u65c5\u884c \u{1F4F7} "A/B\\C|D:E"';
      const entry = RememberedSourceName(
        sourceId: 'sd_vol:42',
        displayName: unicodeName,
        parentFolderName: '\u00c9t\u00e9',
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
        '[{"sourceId": "", "displayName": "EmptyId", "isVolumeRoot": false, "volumeName": "v", "onRemovableVolume": false}]',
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
