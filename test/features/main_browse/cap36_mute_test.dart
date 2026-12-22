import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waketok/app/mute_preferences_providers.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/data/preferences/mute_preferences_store.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/features/main_browse/cap36_mute_entry_icon.dart';
import 'package:waketok/features/main_browse/center_playback_affordance.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/media_chrome_layout.dart';
import 'package:waketok/features/main_browse/pv_transition_guard.dart';
import 'package:waketok/features/main_browse/shared_mute_provider.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../authorization/permission_ui_test_harness.dart';

class _SettledFalse extends MainBrowseVerticalFeedSettled {
  @override
  bool build() => false;
}

class _IdleGuard extends PvTransitionGuardNotifier {
  @override
  PvTransitionGuardState build() => const PvTransitionGuardState();
}

class _CoveringA1Guard extends PvTransitionGuardNotifier {
  @override
  PvTransitionGuardState build() {
    return const PvTransitionGuardState(
      targetAssetId: 'a1',
      coverPosterPath: '/tmp/cover.jpg',
      targetFeedIndex: 0,
    );
  }
}

Widget _isolatedMute(
  List overrides, {
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      pvTransitionGuardProvider.overrideWith(_IdleGuard.new),
      ...overrides,
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: waketokTheme(Brightness.dark),
      home: const Scaffold(
        body: Stack(
          children: [
            Cap36MuteEntryIconSlot(),
          ],
        ),
      ),
    ),
  );
}

Icon _muteGlyph(WidgetTester tester) {
  return tester.widget<Icon>(
    find.descendant(
      of: find.byKey(const Key('cap36MuteEntryIcon')),
      matching: find.byType(Icon),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Cap 36 provider starts from the saved Mute value and persists changes',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      MutePreferencesStore.mutedKey: true,
    });
    final prefs = await SharedPreferences.getInstance();
    final store = MutePreferencesStore(preferences: prefs);
    final saved = await store.isMuted();

    final container = ProviderContainer(
      overrides: [
        mutePreferencesProvider.overrideWithValue(store),
        initialMuteProvider.overrideWithValue(saved),
      ],
    );
    addTearDown(container.dispose);

    expect(container.read(sharedMuteProvider), isTrue);

    container.read(sharedMuteProvider.notifier).toggle();
    expect(container.read(sharedMuteProvider), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(prefs.getBool(MutePreferencesStore.mutedKey), isFalse);

    final relaunched = ProviderContainer(
      overrides: [
        mutePreferencesProvider.overrideWithValue(
          MutePreferencesStore(preferences: prefs),
        ),
        initialMuteProvider.overrideWithValue(await store.isMuted()),
      ],
    );
    addTearDown(relaunched.dispose);
    expect(relaunched.read(sharedMuteProvider), isFalse);
  });

  test('Cap 36 provider defaults to unmuted', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(sharedMuteProvider), isFalse);
  });

  test('Cap 36 launch reads the saved Mute value before runApp', () {
    final source = File('lib/main.dart').readAsStringSync();
    final read = source.indexOf('await mutePreferences.isMuted()');
    final run = source.indexOf('runApp(');
    expect(read, greaterThanOrEqualTo(0));
    expect(run, greaterThan(read));
    expect(
      source.contains('initialMuteProvider.overrideWithValue(initialMuted)'),
      isTrue,
    );
  });

  testWidgets('Cap 36 Mute icon is at Action Column index 3 above album',
      (tester) async {
    final sources = FakeAssetSourceRepository(
      allIds: const ['a1'],
      availabilityById: FakeAssetSourceRepository.deviceLocalForIds(['a1']),
    );
    await tester.pumpWidget(
      permissionUiHarness(
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: sources,
      ),
    );
    await tester.pumpAndSettle();

    final tokens = waketokTheme(Brightness.dark).extension<WakeTokTokens>()!;
    final lowest = mainBrowseActionColumnLowestBottomInset(tokens);
    expect(
      actionColumnBottomInsetForIndex(3, lowest) - lowest,
      closeTo(3 * (kActionColumnHitSize + kActionColumnItemSpacing), 0.01),
    );

    final mute = tester.getRect(find.byKey(const Key('cap36MuteEntryIcon')));
    final album = tester.getRect(find.byKey(const Key('cap19EntryIcon')));
    final share = tester.getRect(find.byKey(const Key('cap25ShareEntryIcon')));

    expect(mute.bottom, lessThan(album.bottom));
    expect(album.bottom, lessThan(share.bottom));
    expect(
      mute.center.dx - album.center.dx,
      closeTo(kCap36MuteButtonShiftX, 0.01),
    );
    expect(mute.width, closeTo(kActionColumnHitSize, 0.01));
    expect(mute.height, closeTo(kActionColumnHitSize, 0.01));
    expect(
      album.top - mute.bottom,
      closeTo(kActionColumnItemSpacing, 0.5),
    );
  });

  testWidgets('Cap 36 Mute icon shows speaker_1 and speaker_slash and toggles',
      (tester) async {
    await tester.pumpWidget(_isolatedMute(const []));
    await tester.pumpAndSettle();

    expect(_muteGlyph(tester).icon, CupertinoIcons.speaker_1);
    expect(_muteGlyph(tester).size, kCap36MuteIconSize);

    final unmutedSemantics = tester.getSemantics(
      find.byKey(const Key('cap36MuteEntryIcon')),
    );
    expect(unmutedSemantics.label, 'Mute');
    expect(
      unmutedSemantics,
      isSemantics(isButton: true, hasToggledState: true, isToggled: false),
    );

    await tester.tap(find.byKey(const Key('cap36MuteEntryIcon')));
    await tester.pumpAndSettle();

    expect(_muteGlyph(tester).icon, CupertinoIcons.speaker_slash);
    final mutedSemantics = tester.getSemantics(
      find.byKey(const Key('cap36MuteEntryIcon')),
    );
    expect(mutedSemantics.label, 'Mute');
    expect(
      mutedSemantics,
      isSemantics(isButton: true, hasToggledState: true, isToggled: true),
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('cap36MuteEntryIcon'))),
    );
    expect(container.read(sharedMuteProvider), isTrue);

    await tester.tap(find.byKey(const Key('cap36MuteEntryIcon')));
    await tester.pumpAndSettle();
    expect(_muteGlyph(tester).icon, CupertinoIcons.speaker_1);
    expect(container.read(sharedMuteProvider), isFalse);
  });

  testWidgets(
    'Cap 36 Mute glyph is centered in the 48pt hit area in both states',
    (tester) async {
      await tester.pumpWidget(_isolatedMute(const []));
      await tester.pumpAndSettle();

      expect(kCap36MuteIconSize, 36);
      expect(kCap36MuteButtonShiftX, 1.5);

      Finder glyph() => find.descendant(
        of: find.byKey(const Key('cap36MuteEntryIcon')),
        matching: find.byType(Icon),
      );

      final hit = tester.getRect(find.byKey(const Key('cap36MuteEntryIcon')));
      expect(_muteGlyph(tester).icon, CupertinoIcons.speaker_1);
      expect(_muteGlyph(tester).size, kCap36MuteIconSize);
      expect(
        tester.getRect(glyph()).center.dx,
        closeTo(hit.center.dx, 0.01),
      );
      expect(
        tester.getRect(glyph()).center.dy,
        closeTo(hit.center.dy, 0.01),
      );

      await tester.tap(find.byKey(const Key('cap36MuteEntryIcon')));
      await tester.pumpAndSettle();

      final mutedHit = tester.getRect(
        find.byKey(const Key('cap36MuteEntryIcon')),
      );
      expect(_muteGlyph(tester).icon, CupertinoIcons.speaker_slash);
      expect(_muteGlyph(tester).size, kCap36MuteIconSize);
      expect(mutedHit, hit);
      expect(
        tester.getRect(glyph()).center.dx,
        closeTo(mutedHit.center.dx, 0.01),
      );
      expect(
        tester.getRect(glyph()).center.dy,
        closeTo(mutedHit.center.dy, 0.01),
      );
      expect(hit.width, closeTo(kActionColumnHitSize, 0.01));
      expect(hit.height, closeTo(kActionColumnHitSize, 0.01));
    },
  );

  testWidgets('Cap 36 Mute icon VoiceOver label is 静音 in zh-Hans',
      (tester) async {
    await tester.pumpWidget(
      _isolatedMute(const [], locale: const Locale('zh', 'Hans')),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.byKey(const Key('cap36MuteEntryIcon'))).label,
      '静音',
    );
  });

  testWidgets('Cap 36 Mute icon stays enabled and undimmed', (tester) async {
    await tester.pumpWidget(_isolatedMute(const []));
    await tester.pumpAndSettle();

    final inkWell = tester.widget<InkWell>(
      find.byKey(const Key('cap36MuteEntryIcon')),
    );
    expect(inkWell.onTap, isNotNull);
    expect(
      find.descendant(
        of: find.byKey(const Key('cap36MuteEntryIcon')),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('cap36MuteEntryIcon')),
        matching: find.byType(Opacity),
      ),
      findsNothing,
    );
  });

  testWidgets('Cap 36 Mute icon hides while the feed is unsettled',
      (tester) async {
    await tester.pumpWidget(
      _isolatedMute([
        mainBrowseCurrentAssetIdProvider.overrideWith((ref) => 'a1'),
        mainBrowseVerticalFeedSettledProvider.overrideWith(_SettledFalse.new),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap36MuteEntryIcon')), findsNothing);
  });

  testWidgets('Cap 36 Mute icon hides under transition cover', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mainBrowseCurrentAssetIdProvider.overrideWith((ref) => 'a1'),
          pvTransitionGuardProvider.overrideWith(_CoveringA1Guard.new),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: waketokTheme(Brightness.dark),
          home: const Scaffold(
            body: Stack(children: [Cap36MuteEntryIconSlot()]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap36MuteEntryIcon')), findsNothing);
  });
}
