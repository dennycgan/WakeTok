import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_listen_session.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/listen_repository_provider.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/main_browse/cap19_browse_toast.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/order_control_half_sheet.dart';
import 'package:waketok/features/main_browse/playback_activation_source.dart';
import 'package:waketok/features/main_browse/vertical_media_feed.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_listen_repository.dart';
import '../../library_smoke/fake_live_photo_repository.dart';
import '../../library_smoke/fake_media_display_repository.dart';
import '../../library_smoke/fake_playback_repository.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

/// Cap 40.4b: Listen mode entry, Confirm table, Reset and Exit in the Order
/// half-sheet, plus the Order slot gate and the sheet height.

const _slot = Key('mainBrowseOrderActionSlot');
const _sheet = Key('orderControlHalfSheet');
const _switch = Key('orderControlListenSwitch');
const _repeatOne = Key('orderControlListenRepeatOne');
const _autoAdvance = Key('orderControlListenAutoAdvance');
const _exit = Key('orderControlListenExit');
const _noVideos = Key('orderControlListenNoVideos');
const _confirm = Key('orderControlConfirm');
const _cancel = Key('orderControlCancel');
const _reset = Key('orderControlReset');
const _noVideosToast = Key('listenModeNoVideosToast');
const _startFailedToast = Key('listenModeStartFailedToast');
const _oldest = Key('orderControlOption_oldestFirst');
const _open = Key('orderSheetTestOpen');

const _maxListenSheetHeight = 560.0;

class _Rig {
  _Rig(this.tester);

  final WidgetTester tester;
  final playback = FakePlaybackRepository();
  final live = FakeLivePhotoRepository(autoReady: true);
  final display = FakeMediaDisplayRepository();
  final listen = FakeListenRepository();
  late final FakeAssetSourceRepository sources;
  late final ProviderContainer container;
  late final AppLocalizations l10n;

  /// Sources whose resolve throws.
  final Set<SourceReference> failing = <SourceReference>{};

  /// When set, every resolve waits for it.
  Completer<void>? readHold;

  Future<void> pump({
    List<String> ids = const ['v1', 'v2', 'v3'],
    List<String> photosIds = const ['p1'],
    List<String>? videosIds,
    PlatformCapabilities capabilities = PlatformCapabilities.ios,
  }) async {
    seedDecodableStillPaths(display, ids, mediaKind: PlaybackMediaKind.video);
    for (final id in ids) {
      display.displaysById.remove(id);
      display.displayErrorById[id] = 'unsupportedMedia';
    }
    seedDecodableStillPaths(display, photosIds);
    sources = FakeAssetSourceRepository(
      allIds: [...ids, ...photosIds],
      videosIds: videosIds ?? ids,
      photosIds: photosIds,
      availabilityById: FakeAssetSourceRepository.deviceLocalForIds([
        ...ids,
        ...photosIds,
      ]),
    );
    sources.beforeEachResolve = (call) async {
      final reference = sources.resolveHistory[call];
      await readHold?.future;
      if (failing.contains(reference)) {
        throw Exception('resolve failed: $reference');
      }
    };
    await tester.pumpWidget(
      permissionUiHarness(
        disableBrowseAllPrefetch: true,
        locale: const Locale('en'),
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: sources,
        mediaDisplay: display,
        playback: playback,
        livePhoto: live,
        listenRepository: listen,
        platformCapabilities: capabilities,
      ),
    );
    await work();
    container = ProviderScope.containerOf(
      tester.element(find.byType(VerticalMediaFeed)),
    );
    l10n = AppLocalizations.of(tester.element(find.byType(VerticalMediaFeed)))!;
    await container
        .read(browseSessionProvider.notifier)
        .applyConfirmedOrderPreference(OrderPolicy.newestFirst);
    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(0);
    await work();
    clearListenLog();
  }

  Future<void> work([int frames = 15]) async {
    await tester.pump();
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  void clearListenLog() {
    listen.calls.clear();
    listen.plans.clear();
  }

  BrowseListenSessionNotifier get session =>
      container.read(browseListenSessionProvider.notifier);

  BrowseListenSessionState get state =>
      container.read(browseListenSessionProvider);

  OrderPolicy? get preference => container.read(browseOrderPreferenceProvider);

  List<String> get screenIds =>
      container.read(browseSessionProvider).requireValue.orderedAssetIds;

  int get epoch =>
      container.read(browseSessionProvider).requireValue.roundEpoch;

  String get currentId =>
      screenIds[container.read(mainBrowseFeedIndexProvider)];

  bool get resetting => container.read(browseListResetProvider).active;

  String get armCall => 'arm:${l10n.listenModeFallbackTitle}';

  /// Listen calls that start a session or change its repeat mode.
  List<String> get controlCalls => listen.calls
      .where(
        (c) =>
            c.startsWith('arm:') ||
            c == 'enter' ||
            c.startsWith('setRepeatOne:') ||
            c.startsWith('exit:'),
      )
      .toList();

  Future<BrowseListenEnterResult> startEnter({bool repeatOne = false}) =>
      session.enter(
        repeatOne: repeatOne,
        order: OrderPolicy.newestFirst,
        fallbackTitle: l10n.listenModeFallbackTitle,
      );

  Future<void> enterListen({bool repeatOne = false}) async {
    expect(
      await startEnter(repeatOne: repeatOne),
      BrowseListenEnterResult.entered,
    );
    await work(30);
    clearListenLog();
  }

  /// Enter, then fail the list read of a mid-Listen reset.
  Future<void> failMidListenRead() async {
    await enterListen();
    failing.add(SourceReference.videos);
    expect(await startEnter(), BrowseListenEnterResult.readFailed);
    await work(25);
    expect(state.phase, BrowseListenPhase.awaitingPlan);
    expect(state.lastFailure?.kind, BrowseListenFailureKind.enterRead);
    expect(state.coveringMedia, isFalse);
    failing.clear();
    clearListenLog();
  }

  Future<void> tap(Key key, {int frames = 20}) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await work(frames);
  }

  Future<void> openSheet() async {
    await tap(_slot);
    expect(find.byKey(_sheet), findsOneWidget);
  }

  Future<void> confirm() => tap(_confirm, frames: 30);

  SwitchListTile get switchTile =>
      tester.widget<SwitchListTile>(find.byKey(_switch));

  bool buttonEnabled(Key key) =>
      tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed != null;

  bool get slotEnabled =>
      tester
          .widget<InkWell>(
            find.descendant(
              of: find.byKey(_slot),
              matching: find.byType(InkWell),
            ),
          )
          .onTap !=
      null;

  void expectDisplayedRepeat(bool repeatOne) {
    expect(
      tester.getSemantics(find.byKey(_repeatOne)),
      isSemantics(isChecked: repeatOne),
      reason: 'repeat one',
    );
    expect(
      tester.getSemantics(find.byKey(_autoAdvance)),
      isSemantics(isChecked: !repeatOne),
      reason: 'auto-advance',
    );
  }

  void expectEntered({required OrderPolicy order, required bool repeatOne}) {
    expect(controlCalls, [armCall, 'enter']);
    expect(listen.plans.single.order, order);
    expect(listen.plans.single.repeatOne, repeatOne);
    expect(listen.plans.single.fallbackTitle, l10n.listenModeFallbackTitle);
    expect(state.phase, BrowseListenPhase.on);
    expect(state.repeatOne, repeatOne);
    expect(preference, order);
    expect(find.byKey(_sheet), findsNothing);
  }

  Future<void> expectSlotBlocked() async {
    expect(slotEnabled, isFalse);
    await tester.tap(find.byKey(_slot), warnIfMissed: false);
    await work(10);
    expect(find.byKey(_sheet), findsNothing);
  }

  Future<void> dispose() async {
    hideCap19BrowseToast();
    listen.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }
}

Future<_Rig> _rig(
  WidgetTester tester, {
  List<String> ids = const ['v1', 'v2', 'v3'],
  List<String>? videosIds,
  PlatformCapabilities capabilities = PlatformCapabilities.ios,
}) async {
  final rig = _Rig(tester);
  addTearDown(rig.dispose);
  await rig.pump(ids: ids, videosIds: videosIds, capabilities: capabilities);
  return rig;
}

Future<void> _loadRoboto() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('$dir/Roboto-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// The sheet alone, in the same host as T-38.3-23.
Future<void> _pumpSheetHost(
  WidgetTester tester, {
  required Locale locale,
  required double textScale,
  required bool listening,
  List<String> videosIds = const ['a', 'b'],
}) async {
  tester.view.physicalSize = const Size(375, 667);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final listen = FakeListenRepository();
  final container = ProviderContainer(
    overrides: [
      assetSourceRepositoryProvider.overrideWithValue(
        FakeAssetSourceRepository(
          allIds: const ['a', 'b'],
          videosIds: videosIds,
        ),
      ),
      browseEmptyRetryDelaysProvider.overrideWithValue(const []),
      playbackRepositoryProvider.overrideWithValue(FakePlaybackRepository()),
      listenRepositoryProvider.overrideWithValue(listen),
      platformCapabilitiesProvider.overrideWithValue(PlatformCapabilities.ios),
      photosAuthorizationRepositoryProvider.overrideWithValue(
        ControllablePhotosAuthorizationRepository(PhotosAccess.full),
      ),
    ],
  );
  addTearDown(() {
    listen.dispose();
    container.dispose();
  });
  await container.read(browseSessionProvider.future);
  if (listening) {
    expect(
      await container
          .read(browseListenSessionProvider.notifier)
          .enter(
            repeatOne: false,
            order: OrderPolicy.shuffle,
            fallbackTitle: 'Video',
          ),
      BrowseListenEnterResult.entered,
    );
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        theme: waketokTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: _open,
              onPressed: () => showOrderControlHalfSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_open));
  await tester.pumpAndSettle();
}

double _measure(WidgetTester tester, String mode, Locale locale, double scale) {
  final height = tester.getSize(find.byType(OrderControlHalfSheet)).height;
  // ignore: avoid_print
  print('listen order sheet $mode $locale x$scale: $height');
  return height;
}

void _expectOnScreenAndTappable(WidgetTester tester, Key key) {
  final finder = find.byKey(key);
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(0), reason: '$key');
  expect(rect.top, greaterThanOrEqualTo(0), reason: '$key');
  expect(rect.right, lessThanOrEqualTo(375), reason: '$key');
  expect(rect.bottom, lessThanOrEqualTo(667), reason: '$key');
  expect(finder.hitTestable(), findsOneWidget, reason: '$key');
  expect(
    tester.widget<ButtonStyleButton>(finder).onPressed,
    isNotNull,
    reason: '$key',
  );
}

void main() {
  group('Confirm table', () {
    testWidgets('T-40.4b-1 off + switch off: order applies, no Listen calls', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.openSheet();
      expect(rig.switchTile.value, isFalse);
      expect(find.byKey(_repeatOne), findsNothing);
      expect(find.byKey(_autoAdvance), findsNothing);
      await rig.tap(_oldest, frames: 2);
      await rig.confirm();
      expect(find.byKey(_sheet), findsNothing);
      expect(rig.preference, OrderPolicy.oldestFirst);
      expect(rig.listen.calls, isEmpty);
      expect(rig.state.phase, BrowseListenPhase.off);
    });

    testWidgets('T-40.4b-2 off + switch on, same order: enters auto-advance', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.openSheet();
      await rig.tap(_switch, frames: 2);
      expect(rig.listen.calls, isEmpty, reason: 'the switch is a draft');
      rig.expectDisplayedRepeat(false);
      await rig.confirm();
      rig.expectEntered(order: OrderPolicy.newestFirst, repeatOne: false);
      expect(rig.listen.plans.single.orderedAssetIds, ['v1', 'v2', 'v3']);
    });

    testWidgets('T-40.4b-3 off + switch on: enters with draft order, repeat', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.openSheet();
      await rig.tap(_oldest, frames: 2);
      await rig.tap(_switch, frames: 2);
      await rig.tap(_repeatOne, frames: 2);
      await rig.confirm();
      rig.expectEntered(order: OrderPolicy.oldestFirst, repeatOne: true);
    });

    testWidgets('T-40.4b-4 listening + order change: enters again', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen(repeatOne: true);
      await rig.openSheet();
      expect(find.byKey(_switch), findsNothing);
      rig.expectDisplayedRepeat(true);
      await rig.tap(_oldest, frames: 2);
      await rig.confirm();
      rig.expectEntered(order: OrderPolicy.oldestFirst, repeatOne: true);
    });

    testWidgets('T-40.4b-5 listening + only repeat: setRepeatOne, no enter', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      final epoch = rig.epoch;
      await rig.openSheet();
      await rig.tap(_repeatOne, frames: 2);
      await rig.confirm();
      expect(rig.controlCalls, ['setRepeatOne:true']);
      expect(rig.state.repeatOne, isTrue);
      expect(rig.state.phase, BrowseListenPhase.on);
      expect(rig.epoch, epoch);
      expect(find.byKey(_sheet), findsNothing);
    });

    testWidgets('T-40.4b-6 listening + no change: only closes', (tester) async {
      final rig = await _rig(tester);
      await rig.enterListen(repeatOne: true);
      final epoch = rig.epoch;
      await rig.openSheet();
      await rig.confirm();
      expect(find.byKey(_sheet), findsNothing);
      expect(rig.controlCalls, isEmpty);
      expect(rig.state.phase, BrowseListenPhase.on);
      expect(rig.epoch, epoch);
    });

    testWidgets('T-40.4b-7 mid-Listen read failure + repeat change: enters', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.failMidListenRead();
      await rig.openSheet();
      await rig.tap(_repeatOne, frames: 2);
      await rig.confirm();
      rig.expectEntered(order: OrderPolicy.newestFirst, repeatOne: true);
    });

    testWidgets('T-40.4b-8 mid-Listen read failure + order change: enters', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.failMidListenRead();
      await rig.openSheet();
      await rig.tap(_oldest, frames: 2);
      await rig.confirm();
      rig.expectEntered(order: OrderPolicy.oldestFirst, repeatOne: false);
    });

    testWidgets('T-40.4b-9 mid-Listen read failure + no change: only closes', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.failMidListenRead();
      await rig.openSheet();
      await rig.confirm();
      expect(find.byKey(_sheet), findsNothing);
      expect(rig.controlCalls, isEmpty);
      expect(rig.state.phase, BrowseListenPhase.awaitingPlan);
    });

    testWidgets('T-40.4b-10 refused setRepeatOne keeps the previous value', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      rig.listen.setRepeatOneResult = false;
      await rig.openSheet();
      await rig.tap(_repeatOne, frames: 2);
      rig.expectDisplayedRepeat(true);
      await rig.confirm();
      expect(rig.controlCalls, ['setRepeatOne:true']);
      expect(rig.state.repeatOne, isFalse);
      expect(find.byKey(_sheet), findsOneWidget);
      rig.expectDisplayedRepeat(false);
      expect(rig.buttonEnabled(_cancel), isTrue);
      expect(rig.buttonEnabled(_confirm), isTrue);
    });
  });

  group('Reset', () {
    testWidgets('T-40.4b-11 switch off: plain list reset, no arm', (
      tester,
    ) async {
      final rig = await _rig(tester);
      final epoch = rig.epoch;
      await rig.openSheet();
      rig.readHold = Completer<void>();
      await rig.tap(_reset);
      expect(rig.resetting, isTrue);
      rig.readHold!.complete();
      await rig.work(20);
      expect(rig.resetting, isFalse);
      expect(rig.epoch, greaterThan(epoch));
      expect(rig.listen.calls, isEmpty);
      expect(find.byKey(_sheet), findsNothing);
    });

    testWidgets('T-40.4b-12 switch on: enters Listen', (tester) async {
      final rig = await _rig(tester);
      await rig.openSheet();
      await rig.tap(_switch, frames: 2);
      await rig.tap(_reset, frames: 30);
      rig.expectEntered(order: OrderPolicy.newestFirst, repeatOne: false);
    });

    testWidgets('T-40.4b-13 listening: enters with draft order and repeat', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      await rig.openSheet();
      await rig.tap(_oldest, frames: 2);
      await rig.tap(_repeatOne, frames: 2);
      await rig.tap(_reset, frames: 30);
      rig.expectEntered(order: OrderPolicy.oldestFirst, repeatOne: true);
    });

    testWidgets('T-40.4b-14 listening, nothing changed: still enters again', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      await rig.openSheet();
      await rig.tap(_reset, frames: 30);
      rig.expectEntered(order: OrderPolicy.newestFirst, repeatOne: false);
    });

    testWidgets(
      'T-40.4b-14b switch on + order change + arm fail keeps order and list',
      (tester) async {
        final rig = await _rig(tester);
        final prefBefore = rig.preference;
        final idsBefore = List<String>.from(rig.screenIds);
        final epochBefore = rig.epoch;
        await rig.openSheet();
        await rig.tap(_oldest, frames: 2);
        await rig.tap(_switch, frames: 2);
        rig.listen.armFailure = ListenEnterFailure.audioSession;
        await rig.tap(_reset, frames: 30);
        expect(rig.preference, prefBefore);
        expect(rig.screenIds, idsBefore);
        expect(rig.epoch, epochBefore);
        expect(rig.state.phase, BrowseListenPhase.off);
        expect(rig.listen.calls, isNot(contains('enter')));
        hideCap19BrowseToast();
        await tester.pump();
      },
    );
  });

  group('Switch availability', () {
    testWidgets('T-40.4b-15 empty Videos disables the switch', (tester) async {
      final rig = await _rig(tester, ids: const []);
      await rig.openSheet();
      expect(rig.switchTile.onChanged, isNull);
      expect(
        tester.widget<Text>(find.byKey(_noVideos)).data,
        rig.l10n.listenModeNoVideosInList,
      );
    });

    testWidgets('T-40.4b-16 Videos outside the pool disable the switch', (
      tester,
    ) async {
      final rig = await _rig(tester, ids: const [], videosIds: const ['x1']);
      await rig.openSheet();
      expect(rig.switchTile.onChanged, isNull);
      expect(find.byKey(_noVideos), findsOneWidget);
    });

    testWidgets('T-40.4b-17 enabled while the Videos read is pending', (
      tester,
    ) async {
      final rig = await _rig(tester, ids: const []);
      rig.readHold = Completer<void>();
      await rig.openSheet();
      expect(rig.sources.lastResolve, SourceReference.videos);
      expect(rig.switchTile.onChanged, isNotNull);
      expect(find.byKey(_noVideos), findsNothing);
      rig.readHold!.complete();
      await rig.work(5);
      expect(rig.switchTile.onChanged, isNull);
      expect(find.byKey(_noVideos), findsOneWidget);
    });

    testWidgets('T-40.4b-18 enabled when the Videos read throws', (
      tester,
    ) async {
      final rig = await _rig(tester, ids: const []);
      rig.failing.add(SourceReference.videos);
      final readsBefore = rig.sources.resolveCalls;
      await rig.openSheet();
      expect(
        rig.sources.resolveHistory.skip(readsBefore),
        contains(SourceReference.videos),
      );
      expect(rig.switchTile.onChanged, isNotNull);
      expect(find.byKey(_noVideos), findsNothing);
    });

    testWidgets(
      'T-40.4b-18b resolve-failed Browse keeps the switch enabled',
      (tester) async {
        final rig = await _rig(tester);
        rig.failing.add(SourceReference.all);
        await rig.container
            .read(browseListResetProvider.notifier)
            .start();
        await rig.work(30);
        expect(rig.container.read(browseSessionProvider).hasError, isTrue);
        expect(
          find.byKey(const Key('mainBrowseFeedResolveFailed')),
          findsOneWidget,
        );
        final readsBefore = rig.sources.resolveCalls;
        await rig.openSheet();
        expect(rig.switchTile.onChanged, isNotNull);
        expect(find.byKey(_noVideos), findsNothing);
        expect(rig.sources.resolveCalls, readsBefore);
      },
    );

    testWidgets(
      'T-40.4b-18c switch on then empty Videos clears the draft',
      (tester) async {
        final rig = await _rig(tester);
        final hold = Completer<void>();
        rig.readHold = hold;
        await rig.openSheet();
        expect(rig.switchTile.onChanged, isNotNull);
        await rig.tap(_switch, frames: 2);
        expect(rig.switchTile.value, isTrue);
        expect(find.byKey(_autoAdvance), findsOneWidget);
        rig.sources.videosIds = const [];
        hold.complete();
        await rig.work(10);
        expect(rig.switchTile.value, isFalse);
        expect(rig.switchTile.onChanged, isNull);
        expect(find.byKey(_noVideos), findsOneWidget);
        expect(find.byKey(_autoAdvance), findsNothing);
      },
    );
  });

  group('Exit', () {
    testWidgets('T-40.4b-19 Exit uses continueAndHandoff', (tester) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      final owned = rig.state.ownedSessionId!;
      await rig.openSheet();
      await rig.tap(_exit, frames: 30);
      expect(rig.listen.exits, [(owned, ListenExitMode.continueAndHandoff)]);
      expect(rig.state.phase, BrowseListenPhase.off);
      expect(rig.screenIds, ['v1', 'v2', 'v3', 'p1']);
      expect(find.byKey(_sheet), findsNothing);
    });

    testWidgets('T-40.4b-20 Exit disabled while arming and reading', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      // The Order slot is blocked in these phases, so open the sheet first.
      await rig.openSheet();
      expect(rig.buttonEnabled(_exit), isTrue);

      final arm = rig.listen.armHold = Completer<void>();
      final read = rig.readHold = Completer<void>();
      final enter = rig.startEnter();
      await rig.work(5);
      expect(rig.state.phase, BrowseListenPhase.arming);
      expect(rig.buttonEnabled(_exit), isFalse);
      await tester.tap(find.byKey(_exit), warnIfMissed: false);
      await rig.work(2);

      arm.complete();
      await rig.work(5);
      expect(rig.state.phase, BrowseListenPhase.awaitingPlan);
      expect(rig.resetting, isTrue);
      expect(rig.buttonEnabled(_exit), isFalse);
      await tester.tap(find.byKey(_exit), warnIfMissed: false);
      await rig.work(2);
      expect(rig.listen.exits, isEmpty);
      expect(find.byKey(_sheet), findsOneWidget);

      read.complete();
      await rig.work(20);
      expect(await enter, BrowseListenEnterResult.entered);
      expect(rig.buttonEnabled(_exit), isTrue);
    });

    testWidgets('T-40.4b-21 Exit enabled after a mid-Listen read failure', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.failMidListenRead();
      await rig.openSheet();
      expect(rig.buttonEnabled(_exit), isTrue);
      await rig.tap(_exit, frames: 30);
      expect(rig.listen.exits.single.$2, ListenExitMode.continueAndHandoff);
      expect(rig.state.phase, BrowseListenPhase.off);
    });

    testWidgets('T-40.4b-22 Exit lands on the asset Swift advanced to', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      await rig.openSheet();
      rig.listen.debugSetCurrentAsset('v2', wantsPlay: true);
      await rig.work(30);
      expect(rig.currentId, 'v2');
      // Swift moves on again; Feed has not followed when Exit is tapped.
      rig.listen.debugSetCurrentAsset('v3', wantsPlay: true);
      String? handoffId;
      final sub = rig.container.listen<BrowseListenSessionState>(
        browseListenSessionProvider,
        (_, next) {
          if (next.phase == BrowseListenPhase.off) {
            handoffId = rig.session.pendingHandoffAssetId;
          }
        },
      );
      addTearDown(sub.close);
      await tester.tap(find.byKey(_exit));
      await rig.work(30);
      expect(handoffId, 'v3');
      expect(rig.currentId, 'v3');
      expect(
        tester
            .state<VerticalMediaFeedState>(find.byType(VerticalMediaFeed))
            .debugActivationSourceForTest,
        PlaybackActivationSource.listenHandoff,
      );
    });

    testWidgets('T-40.4b-23 Listen ending under the sheet shows the switch', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.enterListen();
      await rig.openSheet();
      expect(find.byKey(_exit), findsOneWidget);
      expect(find.byKey(_switch), findsNothing);
      await rig.session.exit(mode: ListenExitMode.discard);
      await rig.work(20);
      expect(rig.state.phase, BrowseListenPhase.off);
      expect(find.byKey(_sheet), findsOneWidget);
      expect(find.byKey(_exit), findsNothing);
      expect(rig.switchTile.value, isFalse);
      expect(find.byKey(_repeatOne), findsNothing);
    });
  });

  group('Toasts', () {
    Future<_Rig> drafted(WidgetTester tester) async {
      final rig = await _rig(tester);
      await rig.openSheet();
      await rig.tap(_switch, frames: 2);
      return rig;
    }

    void expectToast(WidgetTester tester, Key key, String message) {
      expect(find.byKey(key), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(key), matching: find.text(message)),
        findsOneWidget,
      );
      // The toast timer must end before the test body returns.
      hideCap19BrowseToast();
    }

    void expectNoToast() {
      expect(find.byKey(_noVideosToast), findsNothing);
      expect(find.byKey(_startFailedToast), findsNothing);
    }

    testWidgets('T-40.4b-24 noVideos shows its toast', (tester) async {
      final rig = await drafted(tester);
      rig.sources.videosIds = const [];
      await rig.confirm();
      expect(rig.state.lastFailure?.kind, BrowseListenFailureKind.noVideos);
      expectToast(tester, _noVideosToast, rig.l10n.listenModeNoVideosInList);
    });

    testWidgets('T-40.4b-25 armFailed shows the start-failed toast', (
      tester,
    ) async {
      final rig = await drafted(tester);
      rig.listen.armFailure = ListenEnterFailure.audioSession;
      await rig.confirm();
      expect(rig.state.lastFailure?.kind, BrowseListenFailureKind.arm);
      expectToast(tester, _startFailedToast, rig.l10n.listenModeStartFailed);
    });

    testWidgets('T-40.4b-26 enterFailed shows the start-failed toast', (
      tester,
    ) async {
      final rig = await drafted(tester);
      rig.listen.enterThrowsInvalidPlan = true;
      await rig.confirm();
      expect(rig.state.lastFailure?.kind, BrowseListenFailureKind.enterFailed);
      expectToast(tester, _startFailedToast, rig.l10n.listenModeStartFailed);
    });

    testWidgets('T-40.4b-27 no toast after leaving Browse during arm', (
      tester,
    ) async {
      final rig = await drafted(tester);
      final arm = rig.listen.armHold = Completer<void>();
      rig.listen.armFailure = ListenEnterFailure.audioSession;
      await rig.confirm();
      rig.container
          .read(mainBrowseDestinationProvider.notifier)
          .select(MainBrowseDestination.settings);
      await rig.work(10);
      arm.complete();
      await rig.work(15);
      expectNoToast();
    });

    testWidgets('T-40.4b-28 no toast after leaving Browse during enter', (
      tester,
    ) async {
      final rig = await drafted(tester);
      final enter = rig.listen.enterHold = Completer<void>();
      rig.listen.enterThrowsInvalidPlan = true;
      await rig.confirm();
      rig.container
          .read(mainBrowseDestinationProvider.notifier)
          .select(MainBrowseDestination.settings);
      await rig.work(10);
      enter.complete();
      await rig.work(15);
      expectNoToast();
    });

    // Leaving Browse cancels an enter in flight, so a failure result outside
    // Browse is produced directly to reach the toast guard.
    testWidgets('T-40.4b-29 failure results outside Browse show no toast', (
      tester,
    ) async {
      final rig = await _rig(tester);
      final host = tester.element(find.byKey(_slot));
      rig.container
          .read(mainBrowseDestinationProvider.notifier)
          .select(MainBrowseDestination.settings);
      await rig.work(10);
      Future<BrowseListenEnterResult> start() => startBrowseListenEnter(
        host,
        repeatOne: false,
        order: OrderPolicy.newestFirst,
      );

      rig.listen.armFailure = ListenEnterFailure.audioSession;
      expect(await start(), BrowseListenEnterResult.armFailed);
      await rig.work(5);
      expectNoToast();

      rig.listen.armFailure = null;
      rig.sources.videosIds = const [];
      expect(await start(), BrowseListenEnterResult.noVideos);
      await rig.work(5);
      expectNoToast();
    });
  });

  group('Order slot', () {
    testWidgets('T-40.4b-30 blocked while arming, covered and exiting', (
      tester,
    ) async {
      final rig = await _rig(tester);
      expect(rig.slotEnabled, isTrue);

      final arm = rig.listen.armHold = Completer<void>();
      final enterGate = rig.listen.enterHold = Completer<void>();
      final enter = rig.startEnter();
      await rig.work(5);
      expect(rig.state.phase, BrowseListenPhase.arming);
      await rig.expectSlotBlocked();

      arm.complete();
      await rig.work(10);
      expect(rig.state.phase, BrowseListenPhase.awaitingPlan);
      expect(rig.state.coveringMedia, isTrue);
      expect(rig.resetting, isFalse, reason: 'only the cover blocks here');
      await rig.expectSlotBlocked();

      enterGate.complete();
      await rig.work(20);
      expect(await enter, BrowseListenEnterResult.entered);
      expect(rig.slotEnabled, isTrue);

      final exitGate = rig.listen.exitHold = Completer<void>();
      final exit = rig.session.exit(mode: ListenExitMode.continueAndHandoff);
      await rig.work(5);
      expect(rig.state.phase, BrowseListenPhase.exiting);
      await rig.expectSlotBlocked();
      exitGate.complete();
      await exit;
      await rig.work(20);
      expect(rig.slotEnabled, isTrue);
    });

    testWidgets('T-40.4b-31 blocked during a list reset', (tester) async {
      final rig = await _rig(tester);
      rig.readHold = Completer<void>();
      final reset = rig.container
          .read(browseListResetProvider.notifier)
          .start();
      await rig.work(5);
      expect(rig.resetting, isTrue);
      await rig.expectSlotBlocked();
      rig.readHold!.complete();
      await reset;
      await rig.work(20);
      expect(rig.slotEnabled, isTrue);
    });

    testWidgets('T-40.4b-32 enabled after a mid-Listen read failure', (
      tester,
    ) async {
      final rig = await _rig(tester);
      await rig.failMidListenRead();
      expect(rig.slotEnabled, isTrue);
      await rig.openSheet();
      expect(find.byKey(_exit), findsOneWidget);
    });
  });

  testWidgets('T-40.4b-33 switch, options and Exit carry their labels', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await _rig(tester);
    await rig.openSheet();
    expect(
      tester.getSemantics(find.byKey(_switch)),
      isSemantics(
        label: rig.l10n.listenModeSwitch,
        hasToggledState: true,
        isToggled: false,
        hasTapAction: true,
      ),
    );
    await rig.tap(_switch, frames: 2);
    expect(
      tester.getSemantics(find.byKey(_repeatOne)),
      isSemantics(label: rig.l10n.listenModeRepeatOne, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.byKey(_autoAdvance)),
      isSemantics(label: rig.l10n.listenModeAutoAdvance, isChecked: true),
    );
    await rig.confirm();
    await rig.openSheet();
    expect(
      tester.getSemantics(find.byKey(_repeatOne)),
      isSemantics(label: rig.l10n.listenModeRepeatOne),
    );
    expect(
      tester.getSemantics(find.byKey(_autoAdvance)),
      isSemantics(label: rig.l10n.listenModeAutoAdvance),
    );
    expect(
      tester.getSemantics(find.byKey(_exit)),
      isSemantics(
        label: rig.l10n.listenModeExit,
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  group('Android', () {

    /// Cap 27.4 / Cap 38 HEAD geometry on 375×667 (no Listen UI).
    testWidgets('T-40.4b-34b sheet height and control positions match HEAD', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final rig = await _rig(
        tester,
        capabilities: PlatformCapabilities.android,
      );
      await rig.openSheet();
      final sheet = tester.getRect(find.byKey(_sheet));
      final title = tester.getRect(
        find.text(rig.l10n.mainBrowseOrderSheetTitle),
      );
      final newest = tester.getRect(
        find.byKey(const Key('orderControlOption_newestFirst')),
      );
      final confirm = tester.getRect(find.byKey(_confirm));
      final cancel = tester.getRect(find.byKey(_cancel));
      expect(sheet.height, 324);
      expect(sheet.top, 343);
      expect(title.top, 380.5);
      expect(title.left, 16);
      expect(newest.top, 419);
      expect(newest.left, 16);
      expect(confirm.top, 595);
      expect(confirm.left, 193.5);
      expect(confirm.right, 359);
      expect(cancel.top, 595);
      expect(cancel.left, 16);
    });


    void expectNoListenControls() {
      for (final key in [_switch, _repeatOne, _autoAdvance, _exit, _noVideos]) {
        expect(find.byKey(key), findsNothing, reason: '$key');
      }
    }

    testWidgets('T-40.4b-34 no switch; Confirm applies the order only', (
      tester,
    ) async {
      final rig = await _rig(
        tester,
        capabilities: PlatformCapabilities.android,
      );
      final readsBefore = rig.sources.resolveCalls;
      await rig.openSheet();
      expectNoListenControls();
      expect(
        rig.sources.resolveHistory.skip(readsBefore),
        isNot(contains(SourceReference.videos)),
      );
      await rig.tap(_oldest, frames: 2);
      await rig.confirm();
      expect(find.byKey(_sheet), findsNothing);
      expect(rig.preference, OrderPolicy.oldestFirst);
      expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
      expect(rig.listen.calls, isEmpty);
    });

    testWidgets('T-40.4b-35 Reset stays a plain list reset', (tester) async {
      final rig = await _rig(
        tester,
        capabilities: PlatformCapabilities.android,
      );
      final epoch = rig.epoch;
      await rig.openSheet();
      await rig.tap(_reset, frames: 30);
      expect(find.byKey(_sheet), findsNothing);
      expect(rig.epoch, greaterThan(epoch));
      expect(rig.listen.calls, isEmpty);
    });
  });

  // Same order as T-38.3-23: Chinese on the square test font, then English
  // with Roboto. Loading a font lasts for the rest of the file.
  void fits(Locale locale) {
    for (final scale in const [1.0, 1.15]) {
      testWidgets('T-40.4b-36 375x667 expanded $locale at $scale fits', (
        tester,
      ) async {
        await _pumpSheetHost(
          tester,
          locale: locale,
          textScale: scale,
          listening: false,
        );
        expect(find.byKey(_noVideos), findsNothing);
        _measure(tester, 'off', locale, scale);
        await tester.tap(find.byKey(_switch));
        await tester.pumpAndSettle();
        expect(find.byKey(_autoAdvance), findsOneWidget);
        final height = _measure(tester, 'expanded', locale, scale);
        expect(tester.takeException(), isNull);
        _expectOnScreenAndTappable(tester, _cancel);
        _expectOnScreenAndTappable(tester, _confirm);
        expect(
          height,
          lessThanOrEqualTo(_maxListenSheetHeight),
          reason: 'expanded $locale x$scale measured $height',
        );
        await tester.tap(find.byKey(_cancel));
        await tester.pumpAndSettle();
        expect(find.byKey(_sheet), findsNothing);
      });

      testWidgets('T-40.4b-37 375x667 listening $locale at $scale fits', (
        tester,
      ) async {
        await _pumpSheetHost(
          tester,
          locale: locale,
          textScale: scale,
          listening: true,
        );
        expect(find.byKey(_repeatOne), findsOneWidget);
        final height = _measure(tester, 'listening', locale, scale);
        expect(tester.takeException(), isNull);
        for (final key in [_cancel, _confirm, _exit]) {
          _expectOnScreenAndTappable(tester, key);
        }
        expect(
          height,
          lessThanOrEqualTo(_maxListenSheetHeight),
          reason: 'listening $locale x$scale measured $height',
        );
        await tester.tap(find.byKey(_exit));
        await tester.pumpAndSettle();
        expect(find.byKey(_sheet), findsNothing);
      });

      testWidgets(
        'T-40.4b-38 375x667 no-videos $locale at $scale fits under 560',
        (tester) async {
          await _pumpSheetHost(
            tester,
            locale: locale,
            textScale: scale,
            listening: false,
            videosIds: const [],
          );
          expect(find.byKey(_noVideos), findsOneWidget);
          expect(
            tester.widget<SwitchListTile>(find.byKey(_switch)).onChanged,
            isNull,
          );
          final height = _measure(tester, 'no-videos', locale, scale);
          expect(tester.takeException(), isNull);
          _expectOnScreenAndTappable(tester, _cancel);
          _expectOnScreenAndTappable(tester, _confirm);
          expect(
            height,
            lessThanOrEqualTo(_maxListenSheetHeight),
            reason: 'no-videos $locale x$scale measured $height',
          );
        },
      );
    }
  }

  fits(const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'));
  group('Roboto', () {
    setUpAll(_loadRoboto);
    fits(const Locale('en'));
  });
}
