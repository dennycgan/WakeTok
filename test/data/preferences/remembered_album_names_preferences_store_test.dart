import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/data/preferences/remembered_album_names_preferences_store.dart';
import 'package:waketok/data/preferences/remembered_source_names_preferences_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RememberedAlbumNamesPreferencesStore', () {
    test('uses a dedicated key distinct from Android remembered source names', () {
      expect(
        RememberedAlbumNamesPreferencesStore.storageKey,
        isNot(RememberedSourceNamesPreferencesStore.storageKey),
      );
    });

    test('saves and loads album id to display name entries', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = RememberedAlbumNamesPreferencesStore(preferences: prefs);

      expect(await store.loadAll(), isEmpty);

      const entries = <String, String>{
        'alb-1': 'Trips',
        'alb-2': 'Family 2026',
      };
      await store.saveAll(entries);

      final reloadedStore = RememberedAlbumNamesPreferencesStore(
        preferences: prefs,
      );
      expect(await reloadedStore.loadAll(), entries);
    });

    test('treats corrupt or unrecognised stored payloads as empty without throwing', () async {
      for (final corrupt in <String>[
        'not json at all',
        '["Trips"]',
        '{"alb-1": 123}',
        '{"alb-1": ""}',
        '{"": "Trips"}',
      ]) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          RememberedAlbumNamesPreferencesStore.storageKey: corrupt,
        });
        final prefs = await SharedPreferences.getInstance();
        final store = RememberedAlbumNamesPreferencesStore(preferences: prefs);

        expect(
          await store.loadAll(),
          isEmpty,
          reason: 'corrupt payload should load as empty: $corrupt',
        );
      }
    });
  });
}
