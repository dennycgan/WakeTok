import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_listen_session.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/mute_preferences_providers.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/resolved_source.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/main_browse/cap19_left_swipe_append_controller.dart';
import 'package:waketok/features/main_browse/feed_page_media.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/order_control_half_sheet.dart';
import 'package:waketok/features/main_browse/playback_activation_source.dart';
import 'package:waketok/features/main_browse/playback_coordinator_provider.dart';
import 'package:waketok/features/main_browse/pv_transition_guard.dart';
import 'package:waketok/features/main_browse/shared_mute_provider.dart';
import 'package:waketok/features/main_browse/vertical_media_feed.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_listen_repository.dart';
import '../../library_smoke/fake_live_photo_repository.dart';
import '../../library_smoke/fake_media_display_repository.dart';
import '../../library_smoke/fake_playback_repository.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

class _FailingSources extends FakeAssetSourceRepository {
  _FailingSources({
    required super.allIds,
    required super.videosIds,
    required super.photosIds,
    required super.availabilityById,
  });

  final Set<SourceReference> failing = <SourceReference>{};

  @override
  Future<ResolvedSource> resolve(SourceReference reference) async {
    if (failing.contains(reference)) {
      throw Exception('resolve failed: $reference');
    }
    return super.resolve(reference);
  }
}

/// Cap 40.4a: Feed Listen follow, handoff, chrome disable, leave paths.
class ListenFeedRig {
  ListenFeedRig(this.tester);

  final WidgetTester tester;
  final playback = FakePlaybackRepository();
  final live = FakeLivePhotoRepository(autoReady: true);
  final display = FakeMediaDisplayRepository();
  final listen = FakeListenRepository();
  late final FakeAssetSourceRepository sources;
  late final ProviderContainer container;

  Future<void> pump({
    List<String> ids = const ['v1', 'v2', 'v3'],
    List<String> photosIds = const ['p1'],
    PlatformCapabilities capabilities = PlatformCapabilities.ios,
  }) async {
    seedDecodableStillPaths(
      display,
      ids,
      mediaKind: PlaybackMediaKind.video,
    );
    for (final id in ids) {
      display.displaysById.remove(id);
      display.displayErrorById[id] = 'unsupportedMedia';
    }
    seedDecodableStillPaths(display, photosIds);
    final failing = _FailingSources(
      allIds: [...ids, ...photosIds],
      videosIds: ids,
      photosIds: photosIds,
      availabilityById: FakeAssetSourceRepository.deviceLocalForIds([
        ...ids,
        ...photosIds,
      ]),
    );
    sources = failing;
    await tester.pumpWidget(
      permissionUiHarness(
        disableBrowseAllPrefetch: true,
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
    await container
        .read(browseSessionProvider.notifier)
        .applyConfirmedOrderPreference(OrderPolicy.newestFirst);
    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(0);
    await work();
    playback.calls.clear();
    playback.intentCalls.clear();
    listen.calls.clear();
  }

  Future<void> work([int frames = 15]) async {
    await tester.pump();
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> settleFirst() async {
    await pumpUntilStillCoverReadyForAsset(tester, 'v1');
    await work(30);
  }

  BrowseListenSessionNotifier get listenSession =>
      container.read(browseListenSessionProvider.notifier);

  Future<void> enterListen({bool repeatOne = false}) async {
    final l10n = AppLocalizations.of(
      tester.element(find.byType(VerticalMediaFeed)),
    )!;
    expect(
      await listenSession.enter(
        repeatOne: repeatOne,
        order: OrderPolicy.newestFirst,
        fallbackTitle: l10n.listenDebugVideo,
      ),
      BrowseListenEnterResult.entered,
    );
    await work(40);
  }

  int get owned =>
      container.read(browseListenSessionProvider).ownedSessionId!;

  Future<void> dispose() async {
    listen.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }
}

Finder _ink(String key) => find.byKey(Key(key));

void _expectChromeDisabled(WidgetTester tester) {
  for (final key in [
    'cap19EntryIcon',
    'cap24MoreEntryIcon',
    'cap25ShareEntryIcon',
    'cap36MuteEntryIcon',
  ]) {
    expect(tester.widget<InkWell>(_ink(key)).onTap, isNull, reason: key);
    final semantics = tester.getSemantics(_ink(key));
    expect(
      semantics.flagsCollection.isEnabled.toBoolOrNull(),
      isFalse,
      reason: key,
    );
  }
}

void _expectChromeEnabled(WidgetTester tester) {
  for (final key in [
    'cap19EntryIcon',
    'cap24MoreEntryIcon',
    'cap25ShareEntryIcon',
    'cap36MuteEntryIcon',
  ]) {
    expect(tester.widget<InkWell>(_ink(key)).onTap, isNotNull, reason: key);
    final semantics = tester.getSemantics(_ink(key));
    expect(
      semantics.flagsCollection.isEnabled.toBoolOrNull(),
      isTrue,
      reason: key,
    );
  }
}

void main() {
  testWidgets('T-40.4a-1 same-asset handoff: listenHandoff + nav flag false',
      (tester) async {
    final rig = ListenFeedRig(tester);
    addTearDown(rig.dispose);
    await rig.pump(ids: const ['v1', 'v2'], photosIds: const ['p1']);
    await rig.settleFirst();
    await rig.enterListen();
    rig.listen.debugSetCurrentAsset('v1', wantsPlay: true);
    rig.playback.intentCalls.clear();
    expect(
      await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff),
      BrowseListenExitResultKind.exited,
    );
    await rig.work(20);
    expect(
      tester.state<VerticalMediaFeedState>(find.byType(VerticalMediaFeed))
          .debugActivationSourceForTest,
      PlaybackActivationSource.listenHandoff,
    );
    expect(
      rig.playback.calls.where((c) => c.startsWith('seek:0')),
      isEmpty,
    );
    final intents = rig.playback.intentCalls
        .where((i) => i.assetIdentifier == 'v1')
        .toList();
    expect(intents, isNotEmpty);
    expect(
      intents.every((i) => i.startsNewNavigationActivation == false),
      isTrue,
    );
  });

  testWidgets(
    'T-40.4a-2 Settings via leaveBrowse: release in Settings, handoff on return',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      rig.listen.debugSetCurrentAsset('v2', wantsPlay: true);
      await rig.work(5);
      expect(rig.container.read(browseListenSessionProvider).phase,
          BrowseListenPhase.on);

      rig.container
          .read(mainBrowseDestinationProvider.notifier)
          .select(MainBrowseDestination.settings);
      await rig.work(25);

      expect(
        rig.container.read(browseListenSessionProvider).phase,
        BrowseListenPhase.off,
      );
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isFalse,
      );
      expect(
        rig.listenSession.pendingHandoffAssetId,
        isNotNull,
        reason: 'mark must survive Settings (browseActive false)',
      );
      expect(
        rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
        isTrue,
      );

      rig.container
          .read(mainBrowseDestinationProvider.notifier)
          .select(MainBrowseDestination.browse);
      await rig.work(25);
      expect(rig.listenSession.pendingHandoffAssetId, isNull);
      expect(
        tester.state<VerticalMediaFeedState>(find.byType(VerticalMediaFeed))
            .debugActivationSourceForTest,
        PlaybackActivationSource.listenHandoff,
      );
      expect(
        rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
        isTrue,
      );
    },
  );

  testWidgets(
    'T-40.4a-3 opaque Create cover: hold until return, stay paused, no play',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      rig.listen.debugSetCurrentAsset('v1', wantsPlay: true);
      await rig.work(5);

      final exitGate = Completer<void>();
      rig.listen.exitHold = exitGate;

      final nav = Navigator.of(tester.element(find.byType(VerticalMediaFeed)));
      rig.container.read(browseCoveringRouteOpenProvider.notifier).setOpen(true);
      final pushed = nav.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(
            backgroundColor: Color(0xFF000000),
            body: SizedBox.expand(child: Text('cover')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('cover'), findsOneWidget);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isTrue,
        reason: 'exit still gated while cover is up',
      );

      exitGate.complete();
      await rig.work(20);
      // Opaque route may keep Feed paused; hold may remain until pop.
      expect(
        rig.container.read(browseListenSessionProvider).phase,
        BrowseListenPhase.off,
      );
      expect(
        rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
        isFalse,
      );

      rig.playback.calls.clear();
      nav.pop();
      rig.container.read(browseCoveringRouteOpenProvider.notifier).setOpen(false);
      await pushed;
      await rig.work(25);

      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isFalse,
      );
      expect(
        rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
        isFalse,
      );
      expect(
        rig.playback.calls
            .where((c) => c == 'play' || c == 'playFromCurrentPosition'),
        isEmpty,
      );
    },
  );

  testWidgets(
    'T-40.4a-4 restore remount: old page dispose does not Browse-pause',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      final pausesBefore = rig.playback.calls.where((c) => c == 'pause').length;
      rig.listen.debugSetCurrentAsset('v2', wantsPlay: true);
      await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff);
      await rig.work(25);
      final pausesAfter = rig.playback.calls.where((c) => c == 'pause').length;
      expect(pausesAfter, pausesBefore);
    },
  );

  testWidgets(
    'T-40.4a-5 arm failure resumes exactly once without nav activation',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.work(40);
      rig.playback.calls.clear();
      rig.playback.intentCalls.clear();

      rig.listen.armFailure = ListenEnterFailure.audioSession;
      final l10n = AppLocalizations.of(
        tester.element(find.byType(VerticalMediaFeed)),
      )!;
      expect(
        await rig.listenSession.enter(
          repeatOne: false,
          order: OrderPolicy.newestFirst,
          fallbackTitle: l10n.listenDebugVideo,
        ),
        BrowseListenEnterResult.armFailed,
      );
      await rig.work(30);

      final plays = rig.playback.calls
          .where((c) => c == 'play' || c == 'playFromCurrentPosition')
          .toList();
      expect(plays, hasLength(1));
      expect(
        rig.playback.calls.where((c) => c.startsWith('seek:0')),
        isEmpty,
      );
      expect(rig.playback.intentCalls, isNotEmpty);
      expect(
        rig.playback.intentCalls
            .every((i) => i.startsNewNavigationActivation == false),
        isTrue,
      );
    },
  );

  testWidgets(
    'T-40.4a-6 placeholder: land first, next false retreats, no advanceToNextRound',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump(ids: const ['v1', 'v2']);
      await rig.settleFirst();
      await rig.enterListen();
      final epochBefore =
          rig.container.read(browseSessionProvider).requireValue.roundEpoch;
      final feed =
          tester.state<VerticalMediaFeedState>(find.byType(VerticalMediaFeed));
      final controller = feed.debugPageController;
      expect(controller, isNotNull);
      // Land on last real page so the placeholder neighbor is built, then
      // settle onto the placeholder (do not jump straight to n).
      controller!.jumpToPage(1);
      await rig.work(5);
      await tester.drag(find.byType(PageView), const Offset(0, -280));
      await rig.work(20);
      expect(
        find.byKey(
          const Key('mainBrowseEndlessRoundPlaceholder'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );

      rig.listen.nextResult = false;
      final l10n = AppLocalizations.of(
        tester.element(find.byType(VerticalMediaFeed)),
      )!;
      feed.debugAdvanceEndlessRound(l10n);
      await rig.work(25);

      expect(find.byKey(const Key('mainBrowseEndlessRoundPlaceholder')),
          findsNothing);
      expect(rig.container.read(mainBrowseFeedIndexProvider), 1);
      expect(
        rig.container.read(browseSessionProvider).requireValue.roundEpoch,
        epochBefore,
      );
      expect(rig.listen.calls.where((c) => c == 'next'), isNotEmpty);
    },
  );

  testWidgets(
    'T-40.4a-7 foreign sessionId state does not move the Feed',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      final indexBefore = rig.container.read(mainBrowseFeedIndexProvider);
      rig.listen.debugEmitState(
        ListenState(
          sessionId: rig.owned + 99,
          revision: 99,
          phase: ListenPhase.playing,
          round: 3,
          position: 2,
          playToken: 99,
          assetId: 'v3',
          positionSeconds: 1,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
        ),
        roundIds: const ['v1', 'v2', 'v3'],
      );
      await rig.work(20);
      expect(rig.container.read(mainBrowseFeedIndexProvider), indexBefore);
    },
  );

  testWidgets(
    'T-40.4a-8 Action Column + left-swipe disabled; restored after handoff exit',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await ensureShellMediaCoverVisible(tester);
      await rig.work(10);

      await rig.enterListen();
      expect(rig.container.read(browseListenChromeDisabledProvider), isTrue);
      expect(rig.container.read(cap19LeftSwipeArmingProvider), isFalse);
      _expectChromeDisabled(tester);

      final mutedBefore = rig.container.read(sharedMuteProvider);
      await tester.tap(_ink('cap36MuteEntryIcon'), warnIfMissed: false);
      await rig.work(5);
      expect(rig.container.read(sharedMuteProvider), mutedBefore);
      expect(await rig.container.read(mutePreferencesProvider).isMuted(),
          mutedBefore);

      rig.listen.debugSetCurrentAsset(
        rig.container.read(browseSessionProvider).requireValue.orderedAssetIds.first,
        wantsPlay: true,
      );
      expect(
        await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff),
        BrowseListenExitResultKind.exited,
      );
      await rig.work(25);
      await ensureShellMediaCoverVisible(tester);
      await pumpUntilStillCoverReadyForAsset(
        tester,
        rig.container.read(browseSessionProvider).requireValue.orderedAssetIds[
            rig.container.read(mainBrowseFeedIndexProvider)],
      );
      await rig.work(10);

      expect(rig.container.read(browseListenChromeDisabledProvider), isFalse);
      expect(rig.container.read(cap19LeftSwipeArmingProvider), isTrue);
      _expectChromeEnabled(tester);
    },
  );

  testWidgets('T-40.4a-9 Android capabilities issue no Listen channel calls',
      (tester) async {
    final rig = ListenFeedRig(tester);
    addTearDown(rig.dispose);
    await rig.pump(capabilities: PlatformCapabilities.android);
    await rig.settleFirst();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(VerticalMediaFeed)),
    )!;
    expect(
      await rig.listenSession.enter(
        repeatOne: false,
        order: OrderPolicy.newestFirst,
        fallbackTitle: l10n.listenDebugVideo,
      ),
      BrowseListenEnterResult.unsupported,
    );
    expect(rig.listen.calls, isEmpty);
  });

  testWidgets(
    'T-40.4a-10 background multi-round: foreground aligns once',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump(ids: const ['v1', 'v2', 'v3']);
      await rig.settleFirst();
      await rig.enterListen();
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await rig.work(5);
      rig.listen.debugEmitState(
        ListenState(
          sessionId: rig.owned,
          revision: 10,
          phase: ListenPhase.playing,
          round: 4,
          position: 1,
          playToken: 40,
          assetId: 'v2',
          positionSeconds: 1,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
        ),
        roundIds: const ['v3', 'v1', 'v2'],
      );
      rig.listen.orderOverride = const ['v3', 'v1', 'v2'];
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await rig.work(40);
      expect(
        rig.container.read(browseSessionProvider).requireValue.orderedAssetIds,
        ['v3', 'v1', 'v2'],
      );
      expect(rig.container.read(mainBrowseFeedIndexProvider), 2);
    },
  );

  testWidgets('T-40.4a-11 user swipe sends one playAsset with id',
      (tester) async {
    final rig = ListenFeedRig(tester);
    addTearDown(rig.dispose);
    await rig.pump();
    await rig.settleFirst();
    await rig.enterListen();
    rig.listen.calls.clear();
    await tester.drag(find.byType(PageView), const Offset(0, -280));
    await rig.work(40);
    final plays =
        rig.listen.calls.where((c) => c.startsWith('playAsset:')).toList();
    expect(plays, ['playAsset:v2']);
    expect(rig.container.read(mainBrowseFeedIndexProvider), 1);
  });

  testWidgets('T-40.4a-12 Swift natural next moves page without playAsset',
      (tester) async {
    final rig = ListenFeedRig(tester);
    addTearDown(rig.dispose);
    await rig.pump();
    await rig.settleFirst();
    await rig.enterListen();
    rig.listen.calls.clear();
    final state = rig.listen.debugState;
    rig.listen.debugEmitState(
      ListenState(
        sessionId: state.sessionId,
        revision: state.revision + 1,
        phase: ListenPhase.playing,
        round: state.round,
        position: 1,
        playToken: state.playToken + 1,
        assetId: 'v2',
        positionSeconds: 0,
        durationSeconds: 5,
        repeatOne: false,
        wantsPlay: true,
      ),
    );
    await rig.work(40);
    expect(rig.container.read(mainBrowseFeedIndexProvider), 1);
    expect(rig.listen.calls.where((c) => c.startsWith('playAsset:')), isEmpty);
  });

  testWidgets(
    'T-40.4a-13 Swift change while dragging: follow only after settle',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      final indexBefore = rig.container.read(mainBrowseFeedIndexProvider);
      final gesture =
          await tester.startGesture(tester.getCenter(find.byType(PageView)));
      await gesture.moveBy(const Offset(0, -40));
      await rig.work(5);
      final state = rig.listen.debugState;
      rig.listen.debugEmitState(
        ListenState(
          sessionId: state.sessionId,
          revision: state.revision + 1,
          phase: ListenPhase.playing,
          round: state.round,
          position: 2,
          playToken: state.playToken + 1,
          assetId: 'v3',
          positionSeconds: 0,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
        ),
      );
      await rig.work(10);
      expect(rig.container.read(mainBrowseFeedIndexProvider), indexBefore);
      await gesture.moveBy(const Offset(0, 40));
      await gesture.up();
      await rig.work(40);
      expect(rig.container.read(mainBrowseFeedIndexProvider), 2);
    },
  );

  testWidgets(
    'T-40.4a-14 stale Swift state after user swipe does not pull back',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      final gate = Completer<void>();
      rig.listen.playAssetHold = gate;
      await tester.drag(find.byType(PageView), const Offset(0, -280));
      await rig.work(10);
      final stale = rig.listen.debugState;
      // Stale sounding item while playAsset for v2 is in flight.
      rig.listen.debugEmitState(
        ListenState(
          sessionId: stale.sessionId,
          revision: stale.revision + 5,
          phase: ListenPhase.playing,
          round: stale.round,
          position: 0,
          playToken: stale.playToken,
          assetId: 'v1',
          positionSeconds: 1,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
        ),
      );
      gate.complete();
      await rig.work(40);
      expect(rig.container.read(mainBrowseFeedIndexProvider), 1);
      expect(rig.listen.debugState.assetId, 'v2');
    },
  );

  testWidgets(
    'T-40.4a-15 rubber-band before first: no previous, no playAsset',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      rig.listen.calls.clear();
      await tester.fling(find.byType(PageView), const Offset(0, 280), 1500);
      await rig.work(40);
      expect(rig.listen.calls.where((c) => c == 'previous'), isEmpty);
      expect(rig.listen.calls.where((c) => c.startsWith('playAsset:')), isEmpty);
      expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
    },
  );

  testWidgets(
    'T-40.4a-16 foreground cross-round: page still until order, then one update',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump(ids: const ['v1', 'v2', 'v3']);
      await rig.settleFirst();
      await rig.enterListen();
      final indexBefore = rig.container.read(mainBrowseFeedIndexProvider);
      final idsBefore =
          List<String>.from(
        rig.container.read(browseSessionProvider).requireValue.orderedAssetIds,
      );
      final gate = Completer<void>();
      rig.listen.orderHold = gate;
      final state = rig.listen.debugState;
      rig.listen.orderOverride = const ['v3', 'v1', 'v2'];
      rig.listen.debugEmitState(
        ListenState(
          sessionId: state.sessionId,
          revision: state.revision + 1,
          phase: ListenPhase.playing,
          round: state.round + 1,
          position: 2,
          playToken: state.playToken + 1,
          assetId: 'v2',
          positionSeconds: 0,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
        ),
        roundIds: const ['v3', 'v1', 'v2'],
      );
      await rig.work(15);
      expect(rig.container.read(mainBrowseFeedIndexProvider), indexBefore);
      expect(
        rig.container.read(browseSessionProvider).requireValue.orderedAssetIds,
        idsBefore,
      );
      gate.complete();
      await rig.work(40);
      expect(
        rig.container.read(browseSessionProvider).requireValue.orderedAssetIds,
        ['v3', 'v1', 'v2'],
      );
      expect(rig.container.read(mainBrowseFeedIndexProvider), 2);
    },
  );

  testWidgets(
    'T-40.4a-17 getListenOrder null then success aligns; double null stops',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump(ids: const ['v1', 'v2']);
      await rig.settleFirst();
      await rig.enterListen();

      final state = rig.listen.debugState;
      rig.listen.orderScript = [
        null,
        ['v2', 'v1'],
      ];
      rig.listen.debugEmitState(
        ListenState(
          sessionId: state.sessionId,
          revision: state.revision + 1,
          phase: ListenPhase.playing,
          round: state.round + 1,
          position: 0,
          playToken: state.playToken + 1,
          assetId: 'v2',
          positionSeconds: 0,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
        ),
        roundIds: const ['v2', 'v1'],
      );
      await rig.work(50);
      expect(
        rig.container.read(browseSessionProvider).requireValue.orderedAssetIds,
        ['v2', 'v1'],
      );
      expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
      expect(
        rig.listen.calls.where((c) => c == 'currentOrder').length,
        greaterThanOrEqualTo(2),
      );

      final after = rig.listen.debugState;
      final orderCallsBefore =
          rig.listen.calls.where((c) => c == 'currentOrder').length;
      rig.listen.orderScript = [null, null];
      // Cross-round with both order fetches null: retreat, no infinite retry.
      rig.listen.debugEmitState(
        ListenState(
          sessionId: after.sessionId,
          revision: after.revision + 1,
          phase: ListenPhase.playing,
          round: after.round + 1,
          position: 0,
          playToken: after.playToken + 1,
          assetId: 'v1',
          positionSeconds: 0,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
        ),
      );
      await rig.work(50);
      final orderCallsAfter =
          rig.listen.calls.where((c) => c == 'currentOrder').length;
      expect(orderCallsAfter - orderCallsBefore, lessThanOrEqualTo(2));
      // Neighbor placeholder may exist offstage; the settled page must not be it.
      expect(find.byKey(const Key('mainBrowseEndlessRoundPlaceholder')),
          findsNothing);
      final ids = rig.container
          .read(browseSessionProvider)
          .requireValue
          .orderedAssetIds;
      expect(rig.container.read(mainBrowseFeedIndexProvider), ids.length - 1);
    },
  );

  testWidgets(
    'T-40.4a-18 tap/scrub use Listen APIs, not Browse play/pause',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      await rig.work(20);
      rig.listen.calls.clear();
      rig.playback.calls.clear();

      final token = rig.listen.debugState.playToken;
      final feedPage = mediaFeedPageState(tester, 'v1');
      await feedPage.debugScrubCompleteForTest(2.5);
      await rig.work(10);
      expect(rig.listen.calls.any((c) => c.startsWith('seek:')), isTrue);
      expect(rig.listen.debugState.playToken, token);
      expect(
        rig.playback.calls
            .where((c) => c == 'play' || c == 'pause' || c == 'playFromCurrentPosition'),
        isEmpty,
      );

      rig.listen.calls.clear();
      rig.playback.calls.clear();
      await tester.tap(mediaFeedPageFinder('v1'));
      await rig.work(15);
      expect(rig.listen.calls.where((c) => c == 'pause'), isNotEmpty);
      expect(
        rig.playback.calls
            .where((c) => c == 'play' || c == 'pause' || c == 'playFromCurrentPosition'),
        isEmpty,
      );

      rig.listen.calls.clear();
      await tester.tap(mediaFeedPageFinder('v1'));
      await rig.work(15);
      expect(rig.listen.calls.where((c) => c == 'play'), isNotEmpty);
      expect(
        rig.playback.calls
            .where((c) => c == 'play' || c == 'pause' || c == 'playFromCurrentPosition'),
        isEmpty,
      );
    },
  );

  testWidgets(
    'T-40.4a-19 blocked shows fail chrome; Retry playAsset not Browse load',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      final state = rig.listen.debugState;
      rig.listen.debugEmitState(
        ListenState(
          sessionId: state.sessionId,
          revision: state.revision + 1,
          phase: ListenPhase.blocked,
          round: state.round,
          position: state.position,
          playToken: state.playToken,
          assetId: 'v1',
          positionSeconds: state.positionSeconds,
          durationSeconds: 5,
          repeatOne: false,
          wantsPlay: true,
          blockReason: ListenBlockReason.playbackFailed,
        ),
      );
      await rig.work(30);
      expect(find.byKey(const Key('mainBrowseFeedLayer2Retry')), findsOneWidget);
      rig.listen.calls.clear();
      rig.playback.calls.clear();
      await tester.tap(find.byKey(const Key('mainBrowseFeedLayer2Retry')));
      await rig.work(20);
      expect(rig.listen.calls, contains('playAsset:v1'));
      expect(rig.playback.calls.where((c) => c.startsWith('load:')), isEmpty);
    },
  );

  testWidgets(
    'T-40.4a-20 listen page: no Browse load; sync before surface; no L1 ok',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      rig.playback.calls.clear();
      await rig.enterListen();
      await rig.work(30);
      expect(rig.playback.calls.where((c) => c.startsWith('load:')), isEmpty);
      final syncIdx =
          rig.playback.calls.indexWhere((c) => c.startsWith('sync:v1:'));
      expect(syncIdx, greaterThanOrEqualTo(0));
      final readyIdx = rig.playback.calls
          .indexWhere((c) => c.startsWith('notifyReady:v1'));
      if (readyIdx >= 0) {
        expect(syncIdx, lessThan(readyIdx));
      }
      final page = mediaFeedPageState(tester, 'v1');
      expect(page.debugMedia?.kind, FeedPageMediaKind.video);
    },
  );

  testWidgets(
    'T-40.4a-21 listen swipe: no transition audio suppress / black cover',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      rig.playback.calls.clear();
      await tester.drag(find.byType(PageView), const Offset(0, -280));
      await rig.work(40);
      expect(
        rig.playback.calls
            .where((c) => c.startsWith('transitionAudioSuppressed:true')),
        isEmpty,
      );
      final guard = rig.container.read(pvTransitionGuardProvider);
      expect(guard.isCovering('v1'), isFalse);
      expect(guard.isCovering('v2'), isFalse);
    },
  );

  testWidgets(
    'T-40.4a-22 Retry with enterListenIntent re-enters; plain reset otherwise',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();

      (rig.sources as _FailingSources).failing.add(SourceReference.videos);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(VerticalMediaFeed)),
      )!;
      expect(
        await rig.listenSession.enter(
          repeatOne: true,
          order: OrderPolicy.newestFirst,
          fallbackTitle: l10n.listenDebugVideo,
        ),
        BrowseListenEnterResult.readFailed,
      );
      await rig.work(20);
      expect(find.byKey(const Key('mainBrowseFeedRetry')), findsOneWidget);
      final listenFail =
          rig.container.read(browseSessionProvider).error as BrowseListResetFailure;
      expect(listenFail.enterListenIntent, isTrue);
      expect(listenFail.repeatOne, isTrue);

      (rig.sources as _FailingSources).failing.clear();
      rig.listen.calls.clear();
      rig.listen.plans.clear();
      await tester.tap(find.byKey(const Key('mainBrowseFeedRetry')));
      await rig.work(60);
      expect(rig.listen.calls.where((c) => c == 'enter'), isNotEmpty);
      expect(rig.listen.plans.last.repeatOne, isTrue);
      expect(rig.listen.plans.last.orderedAssetIds, isNotEmpty);
      expect(rig.container.read(browseListenSessionProvider).phase,
          BrowseListenPhase.on);

      // Plain BrowseListResetFailure still uses list reset, not Listen enter.
      await rig.listenSession.exit(mode: ListenExitMode.discard);
      await rig.work(20);
      (rig.sources as _FailingSources).failing
        ..clear()
        ..add(SourceReference.all);
      await startBrowseListReset(
        tester.element(find.byType(VerticalMediaFeed)),
        showWaitImmediately: true,
      );
      await rig.work(30);
      expect(find.byKey(const Key('mainBrowseFeedResolveFailed')), findsOneWidget);
      expect(find.byKey(const Key('mainBrowseFeedRetry')), findsOneWidget);
      final err =
          rig.container.read(browseSessionProvider).error as BrowseListResetFailure;
      expect(err.enterListenIntent, isFalse);
      rig.listen.calls.clear();
      (rig.sources as _FailingSources).failing.clear();
      await tester.tap(find.byKey(const Key('mainBrowseFeedRetry')));
      await rig.work(40);
      expect(
        rig.listen.calls.where((c) => c == 'enter' || c.startsWith('arm:')),
        isEmpty,
      );
    },
  );

  testWidgets(
    'T-40.4a-23 mid-Listen read failure keeps Action Column disabled',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      await rig.enterListen();
      await ensureShellMediaCoverVisible(tester);

      (rig.sources as _FailingSources).failing.add(SourceReference.videos);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(VerticalMediaFeed)),
      )!;
      expect(
        await rig.listenSession.enter(
          repeatOne: false,
          order: OrderPolicy.newestFirst,
          fallbackTitle: l10n.listenDebugVideo,
        ),
        BrowseListenEnterResult.readFailed,
      );
      await rig.work(25);
      expect(find.byKey(const Key('mainBrowseFeedResolveFailed')), findsOneWidget);
      expect(rig.container.read(browseListenChromeDisabledProvider), isTrue);
      _expectChromeDisabled(tester);
    },
  );

  testWidgets(
    'T-40.4a-24 Settings round-trip without Listen matches HEAD (no Listen calls)',
    (tester) async {
      final rig = ListenFeedRig(tester);
      addTearDown(rig.dispose);
      await rig.pump();
      await rig.settleFirst();
      final indexBefore = rig.container.read(mainBrowseFeedIndexProvider);
      final wantsBefore =
          rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay;
      rig.listen.calls.clear();
      rig.container
          .read(mainBrowseDestinationProvider.notifier)
          .select(MainBrowseDestination.settings);
      await rig.work(15);
      rig.container
          .read(mainBrowseDestinationProvider.notifier)
          .select(MainBrowseDestination.browse);
      await rig.work(25);
      expect(rig.listen.calls, isEmpty);
      expect(rig.container.read(mainBrowseFeedIndexProvider), indexBefore);
      expect(
        rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
        wantsBefore,
      );
      expect(
        rig.container.read(browseListenSessionProvider).phase,
        BrowseListenPhase.off,
      );
    },
  );
}
