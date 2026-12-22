import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/data/preferences/mute_preferences_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Cap 36 Mute preference defaults to unmuted and round-trips', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final store = MutePreferencesStore(preferences: prefs);

    expect(await store.isMuted(), isFalse);

    await store.setMuted(true);
    expect(await store.isMuted(), isTrue);
    expect(prefs.getBool(MutePreferencesStore.mutedKey), isTrue);

    await store.setMuted(false);
    expect(await store.isMuted(), isFalse);
    expect(prefs.getBool(MutePreferencesStore.mutedKey), isFalse);
  });

  test('Cap 36 saved Mute value is read by a new store instance', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      MutePreferencesStore.mutedKey: true,
    });
    final prefs = await SharedPreferences.getInstance();

    expect(await MutePreferencesStore(preferences: prefs).isMuted(), isTrue);
  });

  test('Cap 36 failed Mute read is treated as unmuted', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      MutePreferencesStore.mutedKey: 'not-a-bool',
    });
    final prefs = await SharedPreferences.getInstance();

    expect(await MutePreferencesStore(preferences: prefs).isMuted(), isFalse);
  });

  test('Cap 36 rapid Mute writes keep the latest value', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final store = MutePreferencesStore(preferences: prefs);

    await Future.wait([
      store.setMuted(true),
      store.setMuted(false),
      store.setMuted(true),
    ]);

    expect(await store.isMuted(), isTrue);
  });
}
