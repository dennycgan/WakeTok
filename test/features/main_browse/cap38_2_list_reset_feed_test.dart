import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/domain/playback/playback_intent.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/main_browse/center_playback_affordance.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/playback_coordinator_provider.dart';
import 'package:waketok/features/main_browse/wait_chrome_policy.dart';
import 'package:waketok/l10n/app_localizations.dart';

import 'cap38_list_reset_rig.dart';
import 'still_cover_test_helpers.dart';

/// Cap 38.2: how the Feed keeps the old list during a reset and lands on the
/// new one.

void main() {
  testWidgets('T-38.2-11 the same video restarts from a new player', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final generation = rig.page.assignedDisplayGeneration!;

    unawaited(rig.reset.start());
    await rig.work();

    expect(rig.page.assetIdentifier, 'v1');
    expect(rig.page.assignedDisplayGeneration, greaterThan(generation));
    final cleared = rig.playback.calls.indexOf('clearPlaybackPool');
    final loaded = rig.playback.calls.indexOf('load:v1');
    expect(cleared, isNonNegative);
    expect(loaded, greaterThan(cleared));
    expect(rig.playback.calls.lastIndexOf('play'), greaterThan(loaded));
    expect(
      rig.playback.intentCalls.any(
        (i) =>
            i.assetIdentifier == 'v1' &&
            i.wantsPlay &&
            i.startsNewNavigationActivation,
      ),
      isTrue,
    );
    expect(rig.playback.calls.where((c) => c.startsWith('seek')), isEmpty);
    expect(rig.held, isFalse);
    await rig.dispose();
  });

  testWidgets(
    'T-38.2-17 the old list never jumps or activates its first item',
    (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      await rig.swipe(-500);
      expect(rig.page.assetIdentifier, 'v2');
      rig.playback.calls.clear();
      final begins = rig.feed.debugActivationBeginCount;
      final oldController = rig.feed.debugPageController!;
      rig.sources.allIds = const ['n1', 'v1', 'v2'];

      final hold = rig.holdNextRead();
      final done = rig.reset.start();
      await rig.work(10);
      expect(rig.page.assetIdentifier, 'v2', reason: 'old picture stays');

      var oldPage = oldController.page;
      oldController.addListener(() => oldPage = oldController.page);
      hold.complete();
      await done;
      expect(oldPage, 1);
      expect(rig.feed.debugActivationBeginCount, begins);

      await rig.work();
      expect(rig.page.assetIdentifier, 'n1');
      expect(rig.feed.debugActivationBeginCount, begins + 1);
      expect(rig.playback.calls, isNot(contains('load:v1')));
      await rig.dispose();
    },
  );

  testWidgets('T-38.2-12c surface, resume and tap stay silent while held', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    await tester.pump();

    rig.feed.debugBumpForegroundResumeSyncEpoch();
    await rig.work(5);
    // The reset mask takes real taps, so call the old page's handler directly.
    tester
        .widget<MediaPlaybackTapOverlay>(
          find.descendant(
            of: currentFeedPage,
            matching: find.byType(MediaPlaybackTapOverlay),
          ),
        )
        .onTapToggle();
    await rig.work(5);
    expect(rig.plays, 0);

    hold.complete();
    await done;
    // Committed, but the old page is still mounted.
    unawaited(
      rig.container
          .read(playbackCoordinatorProvider)
          .onForegroundResumeSync(
            assetIdentifier: 'v1',
            displayGeneration: rig.page.assignedDisplayGeneration!,
            displayGate: rig.page.currentDisplayGate!,
            permission: const SystemPlaybackPermission(
              isForegroundLifecycle: true,
              isCurrentPage: true,
              isL2ReadyVideo: true,
              isSurfaceReady: true,
              transitionBlocksPlayback: false,
              hasHardPlaybackFailure: false,
            ),
            muted: false,
          ),
    );
    await tester.idle();
    expect(rig.plays, 0);

    await rig.work();
    expect(rig.plays, greaterThan(0));
    await rig.dispose();
  });

  testWidgets('T-38.2-13a a pause survives an iCloud wait, for one item', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    rig.sources.allIds = const ['n1', 'v1', 'v2'];
    seedDecodableStillPaths(rig.display, const [
      'n1',
    ], mediaKind: PlaybackMediaKind.video);
    rig.display.displaysById.remove('n1');
    rig.display.displayErrorById['n1'] = 'unsupportedMedia';
    final download = Completer<void>();

    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    rig.reset
      ..notePauseTap()
      ..notePauseTap();
    hold.complete();
    await done;
    // Registered after the commit: clearing the pool cancels pending loads.
    rig.playback.loadGates['n1'] = download;
    await rig.work();
    expect(rig.page.assetIdentifier, 'n1');
    expect(rig.pageState.debugLayer2InFlight, isTrue);
    expect(rig.plays, 0);

    download.complete();
    await rig.work();
    expect(rig.pageState.debugLayer2InFlight, isFalse);
    expect(rig.plays, 0);

    await rig.swipe(-500);
    expect(rig.page.assetIdentifier, 'v1');
    expect(rig.plays, greaterThan(0));
    final before = rig.plays;
    await rig.swipe(500);
    expect(rig.page.assetIdentifier, 'n1');
    expect(rig.plays, greaterThan(before));
    await rig.dispose();
  });

  testWidgets(
    'T-38.2-18d a paused Live landing stays still; long-press plays',
    (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump(ids: const ['l1', 'v2'], liveIds: const {'l1'});
      await pumpUntilStillCoverReadyForAsset(tester, 'l1');
      await rig.work();
      expect(rig.live.calls, contains('startPlayback'));
      rig.live.calls.clear();

      final hold = rig.holdNextRead();
      final done = rig.reset.start();
      await rig.work(5);
      expect(rig.pageState.debugLiveMotionMounted, isFalse);
      expect(rig.live.calls, contains('stopPlayback'));
      await rig.pageState.debugUserLongPressReplay();
      await rig.work(5);
      expect(rig.live.calls, isNot(contains('startPlayback')));

      rig.reset.notePauseTap();
      hold.complete();
      await done;
      await rig.work();
      await pumpUntilStillCoverReadyForAsset(tester, 'l1');
      await tester.pump(kDefaultA4SuppressBelow);
      await rig.work();
      expect(rig.pageState.debugLivePreparing, isFalse);
      expect(rig.pageState.debugLiveMotionMounted, isFalse);
      expect(rig.live.calls, isNot(contains('requestLivePhoto:l1')));
      expect(rig.live.calls, isNot(contains('startPlayback')));

      await rig.pageState.debugUserLongPressReplay();
      await rig.work();
      expect(rig.live.calls, contains('startPlayback'));
      await rig.dispose();
    },
  );

  testWidgets('a Live landing without a pause plays once', (tester) async {
    final rig = ListResetRig(tester);
    await rig.pump(ids: const ['l1', 'v2'], liveIds: const {'l1'});
    await pumpUntilStillCoverReadyForAsset(tester, 'l1');
    await rig.work();
    rig.live.calls.clear();
    unawaited(rig.reset.start());
    await rig.work();
    await pumpUntilStillCoverReadyForAsset(tester, 'l1');
    await rig.work();
    expect(rig.live.calls.where((c) => c == 'startPlayback'), hasLength(1));
    await rig.dispose();
  });

  testWidgets('T-38.2-15 finished in Settings: starts at 0 on return', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    rig.playback.emitRuntimeEvent(
      const PlaybackRuntimeEvent(
        planId: 'p',
        currentItemIdentifier: 'v1',
        currentIndex: 0,
        playbackPositionSeconds: 7,
        playbackState: PlaybackRuntimeState.playing,
      ),
    );
    await tester.pump();

    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    rig.go(MainBrowseDestination.settings);
    await rig.work();
    hold.complete();
    await done;
    await rig.work();
    expect(rig.held, isTrue);
    expect(rig.plays, 0);

    rig.go(MainBrowseDestination.browse);
    await rig.work();
    expect(rig.held, isFalse);
    expect(rig.page.activationSource.name, 'navigation');
    expect(rig.plays, greaterThan(0));

    rig.go(MainBrowseDestination.settings);
    await rig.work();
    rig.go(MainBrowseDestination.browse);
    await rig.work();
    expect(rig.playback.calls.where((c) => c.startsWith('seek')), isEmpty);
    await rig.dispose();
  });

  testWidgets('back from Settings mid-reset, then another source: it plays', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final stuck = rig.holdNextRead();
    final done = rig.reset.start();
    rig.go(MainBrowseDestination.settings);
    await rig.work();
    rig.go(MainBrowseDestination.browse);
    await rig.work();
    expect(rig.plays, 0);

    rig.selectSource(SourceReference.photos);
    await rig.work();
    expect(await done, BrowseListResetOutcome.superseded);
    expect(rig.page.assetIdentifier, 'p1');
    expect(rig.page.activationSource.name, 'navigation');
    expect(rig.plays, greaterThan(0));
    stuck.complete();
    await rig.dispose();
  });

  testWidgets('T-38.2-16 finished in the background: plays from 0 on return', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.idle();
    hold.complete();
    await done;
    await tester.idle();
    expect(rig.plays, 0);

    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await rig.work();
    expect(rig.page.assetIdentifier, 'v1');
    expect(rig.plays, greaterThan(0));
    expect(rig.playback.calls.where((c) => c.startsWith('seek')), isEmpty);
    await rig.dispose();
  });

  testWidgets(
    'T-38.2-18 a reset during a round change leaves Endless working',
    (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      rig.feed.debugAdvanceEndlessRound(l10n);
      unawaited(rig.reset.start());
      await rig.work();
      expect(find.byKey(const Key('mainBrowseNewRoundToast')), findsNothing);

      final epoch = rig.container
          .read(browseSessionProvider)
          .requireValue
          .roundEpoch;
      rig.feed.debugAdvanceEndlessRound(l10n);
      await rig.work();
      expect(
        rig.container.read(browseSessionProvider).requireValue.roundEpoch,
        epoch + 1,
      );
      expect(rig.page.assetIdentifier, 'v1');
      await rig.dispose();
    },
  );

  testWidgets('T-38.2-18c source switch after the commit drops the pause', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    rig.reset.notePauseTap();
    hold.complete();
    await done;
    expect(rig.held, isTrue);

    rig.selectSource(SourceReference.photos);
    await rig.work();
    expect(rig.held, isFalse);
    expect(rig.page.assetIdentifier, 'p1');
    expect(rig.plays, greaterThan(0));
    await rig.dispose();
  });

  testWidgets('T-38.2-9 and 18b: Retry after a failed reset resets again', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    rig.failReads = true;
    unawaited(rig.reset.start());
    await rig.work();
    expect(
      find.byKey(const Key('mainBrowseFeedResolveFailed')),
      findsOneWidget,
    );
    expect(rig.held, isFalse);

    final hold = rig.holdNextRead();
    await tester.tap(find.byKey(const Key('mainBrowseFeedRetry')));
    await tester.pump();
    final state = rig.container.read(browseListResetProvider);
    expect(state.active, isTrue);
    expect(state.showWait, isTrue);
    expect(state.pausedByUser, isFalse);
    hold.complete();
    await rig.work();
    expect(
      find.byKey(const Key('mainBrowseFeedResolveFailed')),
      findsOneWidget,
    );

    rig.failReads = false;
    rig.playback.calls.clear();
    rig.selectSource(SourceReference.photos);
    await rig.work();
    expect(rig.page.assetIdentifier, 'p1');
    expect(rig.plays, greaterThan(0));
    await rig.dispose();
  });

  testWidgets('T-38.2-9b Retry after another failure does not reset', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    rig.failReads = true;
    rig.selectSource(SourceReference.photos);
    await rig.work();
    expect(
      find.byKey(const Key('mainBrowseFeedResolveFailed')),
      findsOneWidget,
    );
    rig.failReads = false;
    final hold = rig.holdNextRead();
    await tester.tap(find.byKey(const Key('mainBrowseFeedRetry')));
    await tester.pump();
    expect(rig.container.read(browseListResetProvider).active, isFalse);
    expect(rig.held, isFalse);
    hold.complete();
    await rig.work();
    expect(rig.page.assetIdentifier, 'p1');
    await rig.dispose();
  });
}
