import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/access_scope_authority.dart';
import 'package:waketok/app/browse/browse_listen_session.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/listen_repository_provider.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/persistence_policy.dart';
import 'package:waketok/domain/source/source_pool_definition.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/playback_coordinator_provider.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_listen_repository.dart';
import '../../library_smoke/fake_playback_repository.dart';

const _albumA = SourceReference(kind: AssetSourceKind.album, id: 'A');

class _Rig {
  _Rig({
    List<String> allIds = const ['v1', 'v2', 'p1'],
    List<String> videosIds = const ['v1', 'v2'],
    List<String>? albumAIds,
    OrderPolicy order = OrderPolicy.newestFirst,
    PlatformCapabilities capabilities = PlatformCapabilities.ios,
  }) : sources = FakeAssetSourceRepository(
         allIds: allIds,
         videosIds: videosIds,
         photosIds: const ['p1'],
         albumResolveIds: {
           'A': albumAIds ?? allIds,
         },
       ) {
    var seed = 0;
    container = ProviderContainer(
      overrides: [
        assetSourceRepositoryProvider.overrideWithValue(sources),
        playbackRepositoryProvider.overrideWithValue(playback),
        listenRepositoryProvider.overrideWithValue(listen),
        platformCapabilitiesProvider.overrideWithValue(capabilities),
        browseShuffleRandomFactoryProvider.overrideWithValue(
          () => Random(seed++),
        ),
        browseEmptyRetryDelaysProvider.overrideWithValue(const []),
      ],
    );
    sources.beforeEachResolve = (call) async {
      final reference = sources.resolveHistory[call];
      await holds[call]?.future;
      if (failing.contains(reference)) {
        throw PlatformException(code: AppError.unknown.name);
      }
    };
    container.read(browseOrderPreferenceProvider.notifier).setPreference(order);
    addTearDown(() {
      listen.dispose();
      container.dispose();
    });
  }

  final FakeAssetSourceRepository sources;
  final playback = FakePlaybackRepository();
  final listen = FakeListenRepository();
  final holds = <int, Completer<void>>{};
  final failing = <SourceReference>{};
  late final ProviderContainer container;

  Completer<void> holdNextRead() =>
      holds[sources.resolveCalls] = Completer<void>();

  BrowseListenSessionNotifier get listenSession =>
      container.read(browseListenSessionProvider.notifier);

  BrowseListenSessionState get listenState =>
      container.read(browseListenSessionProvider);

  List<String> get screenIds =>
      container.read(browseSessionProvider).requireValue.orderedAssetIds;

  BrowseListenBypass? get bypass =>
      container.read(browseSessionProvider.notifier).listenBypass;

  Future<BrowseListenEnterResult> enter({
    bool repeatOne = false,
    OrderPolicy order = OrderPolicy.newestFirst,
    String title = 'Video',
  }) {
    return listenSession.enter(
      repeatOne: repeatOne,
      order: order,
      fallbackTitle: title,
    );
  }

  Future<void> loadAlbum() async {
    container.read(browseChromeStateProvider.notifier).startEphemeralPool(
      SourcePoolDefinition(
        id: 'pool',
        persistencePolicy: PersistencePolicy.ephemeral,
        orderedSourceReferences: const [_albumA],
      ),
    );
    await container.read(browseSessionProvider.future);
  }

  Future<void> loadVideosSource() async {
    container
        .read(browseChromeStateProvider.notifier)
        .selectBuiltIn(SourceReference.videos);
    await container.read(browseSessionProvider.future);
  }

  Future<void> settle() async {
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  int get playCount =>
      playback.calls.where((c) => c == 'play' || c == 'playFromCurrentPosition').length;
}

void main() {
  test('T-40.3-1 enter: screen list == full order filtered by Videos', () async {
    final rig = _Rig(
      allIds: const ['v1', 'p1', 'v2'],
      videosIds: const ['v1', 'v2'],
      order: OrderPolicy.newestFirst,
    );
    await rig.loadAlbum();

    expect(await rig.enter(), BrowseListenEnterResult.entered);
    await rig.settle();

    // Full pool newest order is coalesced ['v1','p1','v2']; Videos → ['v1','v2'].
    expect(rig.screenIds, ['v1', 'v2']);
    expect(rig.bypass!.orderedFullPoolIds, ['v1', 'p1', 'v2']);
    expect(rig.listen.plans.single.orderedAssetIds, ['v1', 'v2']);
    expect(rig.listen.calls.where((c) => c.startsWith('arm:')), hasLength(1));
  });

  test('T-40.3-2 arm failure: lock released, list/order/intent unchanged, no play',
      () async {
    final rig = _Rig();
    await rig.loadAlbum();
    final before = List<String>.from(rig.screenIds);
    final intentBefore =
        rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay;
    final playsBefore = rig.playCount;
    rig.listen.armFailure = ListenEnterFailure.audioSession;

    expect(await rig.enter(), BrowseListenEnterResult.armFailed);
    expect(rig.screenIds, before);
    expect(rig.bypass, isNull);
    expect(rig.listen.plans, isEmpty);
    expect(rig.container.read(playbackCoordinatorProvider).isListenHeld, isFalse);
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      intentBefore,
    );
    expect(rig.playCount, playsBefore);
  });

  test('T-40.3-3 cancel during arm: list unchanged', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    final before = List<String>.from(rig.screenIds);
    final hold = Completer<void>();
    rig.listen.armHold = hold;

    final future = rig.enter();
    await rig.settle();
    expect(rig.listenState.phase, BrowseListenPhase.arming);
    expect(rig.screenIds, before);
    expect(rig.listen.plans, isEmpty);

    await rig.listenSession.leaveBrowse(pauseIntent: false);
    hold.complete();
    expect(await future, BrowseListenEnterResult.cancelled);
    expect(rig.screenIds, before);
    expect(rig.listen.plans, isEmpty);
  });

  test('T-40.3-4 Videos read failure carries enter intent for Retry', () async {
    final rig = _Rig(videosIds: const ['v1']);
    await rig.loadAlbum();
    rig.failing.add(SourceReference.videos);

    expect(await rig.enter(repeatOne: true), BrowseListenEnterResult.readFailed);
    expect(rig.listenState.phase, BrowseListenPhase.off);
    final err = rig.container.read(browseSessionProvider).error;
    expect(err, isA<BrowseListResetFailure>());
    final failure = err! as BrowseListResetFailure;
    expect(failure.enterListenIntent, isTrue);
    expect(failure.repeatOne, isTrue);
  });

  test('T-40.3-5 photos without videos publishes full pool and discards',
      () async {
    final rig = _Rig(
      allIds: const ['p1', 'p2'],
      videosIds: const [],
      albumAIds: const ['p1', 'p2'],
    );
    await rig.loadAlbum();

    expect(await rig.enter(), BrowseListenEnterResult.noVideos);
    expect(rig.screenIds, ['p1', 'p2']);
    expect(rig.bypass, isNull);
    expect(rig.listen.plans, isEmpty);
    expect(rig.listenState.phase, BrowseListenPhase.off);
    expect(rig.container.read(playbackCoordinatorProvider).isListenHeld, isFalse);
  });

  test('T-40.3-6 newest exit restores landing asset and intent', () async {
    final rig = _Rig(
      allIds: const ['v1', 'p1', 'v2'],
      videosIds: const ['v1', 'v2'],
      order: OrderPolicy.newestFirst,
    );
    await rig.loadAlbum();
    await rig.enter();
    await rig.settle();
    rig.listen.debugSetCurrentAsset('v2', wantsPlay: true);

    expect(
      await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff),
      BrowseListenExitResultKind.exited,
    );
    expect(rig.bypass, isNull);
    expect(rig.screenIds, ['v1', 'p1', 'v2']);
    expect(rig.container.read(mainBrowseFeedIndexProvider), 2);
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isTrue,
    );
  });

  test('T-40.3-6b shuffle exit puts landing asset at index 0', () async {
    final rig = _Rig(
      allIds: const ['v1', 'p1', 'v2', 'v3'],
      videosIds: const ['v1', 'v2', 'v3'],
      order: OrderPolicy.shuffle,
    );
    await rig.loadAlbum();
    await rig.enter(order: OrderPolicy.shuffle);
    await rig.settle();
    expect(rig.screenIds.length, 3);
    final target = rig.screenIds.last;
    rig.listen.debugSetCurrentAsset(target, wantsPlay: false);

    expect(
      await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff),
      BrowseListenExitResultKind.exited,
    );
    expect(rig.screenIds.first, target);
    expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isFalse,
    );
    // Full pool length restored (videos + photos).
    expect(rig.screenIds.length, 4);
  });

  test('T-40.3-7 mid-Listen reset arms again and exit still works', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    await rig.enter();
    await rig.settle();
    final firstSession = rig.listenState.ownedSessionId!;

    expect(await rig.enter(repeatOne: true), BrowseListenEnterResult.entered);
    await rig.settle();
    expect(rig.listenState.ownedSessionId, isNot(firstSession));
    expect(rig.listen.calls.where((c) => c.startsWith('arm:')), hasLength(2));

    rig.listen.debugSetCurrentAsset(rig.screenIds.first, wantsPlay: true);
    expect(
      await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff),
      BrowseListenExitResultKind.exited,
    );
    expect(rig.listenState.phase, BrowseListenPhase.off);
  });

  test('T-40.3-8 mid-Listen read failure keeps session and bypass', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    await rig.enter();
    await rig.settle();
    final bypassBefore = rig.bypass;
    expect(bypassBefore, isNotNull);
    final owned = rig.listenState.ownedSessionId!;

    rig.failing.add(SourceReference.videos);
    expect(await rig.enter(), BrowseListenEnterResult.readFailed);
    expect(rig.listenState.phase, BrowseListenPhase.awaitingPlan);
    expect(rig.listenState.ownedSessionId, isNotNull);
    expect(rig.bypass, isNotNull);
    expect(rig.bypass!.orderedFullPoolIds, bypassBefore!.orderedFullPoolIds);
    // Stale session id from the failed arm was superseded — owned should be
    // the latest arm's id (still active awaitingPlan).
    expect(rig.listen.debugState.isActive, isTrue);
    expect(owned, isNonZero);
  });

  test('T-40.3-9 mid-Listen read failure then exit restores old list paused',
      () async {
    final rig = _Rig(
      allIds: const ['v1', 'p1', 'v2'],
      videosIds: const ['v1', 'v2'],
    );
    await rig.loadAlbum();
    await rig.enter();
    await rig.settle();
    final oldFull = List<String>.from(rig.bypass!.orderedFullPoolIds);
    rig.listen.debugSetCurrentAsset('v1', wantsPlay: true);

    rig.failing.add(SourceReference.videos);
    await rig.enter();
    expect(rig.listenState.phase, BrowseListenPhase.awaitingPlan);

    expect(
      await rig.listenSession.leaveBrowse(pauseIntent: false),
      BrowseListenExitResultKind.exited,
    );
    expect(rig.screenIds, oldFull);
    // §3.3 awaitingPlan handoff: Swift returns wantsPlay=false.
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isFalse,
    );
  });

  test('T-40.3-10 Settings leaveBrowse keeps intent; Create forces pause',
      () async {
    final rig = _Rig();
    await rig.loadAlbum();
    await rig.enter();
    await rig.settle();
    rig.listen.debugSetCurrentAsset(rig.screenIds.first, wantsPlay: true);

    expect(
      await rig.listenSession.leaveBrowse(pauseIntent: false),
      BrowseListenExitResultKind.exited,
    );
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isTrue,
    );

    await rig.enter();
    await rig.settle();
    rig.listen.debugSetCurrentAsset(rig.screenIds.first, wantsPlay: true);
    expect(
      await rig.listenSession.leaveBrowse(pauseIntent: true),
      BrowseListenExitResultKind.exited,
    );
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isFalse,
    );
  });

  test('T-40.3-11 leaveBrowse while reading: convert flag + discard', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    final videosHold = Completer<void>();
    var seenVideos = false;
    rig.sources.beforeEachResolve = (call) async {
      final reference = rig.sources.resolveHistory[call];
      if (reference == SourceReference.videos) {
        seenVideos = true;
        await videosHold.future;
      }
    };

    final enterFuture = rig.enter();
    await rig.settle();
    for (var i = 0; i < 80 && !seenVideos; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(seenVideos, isTrue);
    expect(rig.listenState.phase, BrowseListenPhase.awaitingPlan);

    await rig.listenSession.leaveBrowse(pauseIntent: true);
    videosHold.complete();
    await enterFuture;
    await rig.settle();

    expect(rig.listenState.phase, BrowseListenPhase.off);
    expect(rig.listen.exits, isNotEmpty);
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isFalse,
    );
    // Converted to normal: full pool on screen (includes photo).
    expect(rig.screenIds, contains('p1'));
    expect(rig.bypass, isNull);
  });

  test('T-40.3-12 empty pool returns emptyPool', () async {
    final rig = _Rig(allIds: const [], videosIds: const [], albumAIds: const []);
    await rig.loadAlbum();
    expect(await rig.enter(), BrowseListenEnterResult.emptyPool);
    expect(rig.listenState.phase, BrowseListenPhase.off);
    expect(rig.container.read(playbackCoordinatorProvider).isListenHeld, isFalse);
  });

  test('T-40.3-13 All ranks failure carries enter intent', () async {
    final albumA = const SourceReference(kind: AssetSourceKind.album, id: 'A');
    final albumB = const SourceReference(kind: AssetSourceKind.album, id: 'B');
    final sources = FakeAssetSourceRepository(
      allIds: const [],
      videosIds: const ['v1'],
      albumResolveIds: const {
        'A': ['v1', 'p1'],
        'B': ['v2'],
      },
    );
    // Multi-source newest needs All ranks — empty All → failure.
    final listen = FakeListenRepository();
    final playback = FakePlaybackRepository();
    final container = ProviderContainer(
      overrides: [
        assetSourceRepositoryProvider.overrideWithValue(sources),
        playbackRepositoryProvider.overrideWithValue(playback),
        listenRepositoryProvider.overrideWithValue(listen),
        platformCapabilitiesProvider.overrideWithValue(PlatformCapabilities.ios),
        browseShuffleRandomFactoryProvider.overrideWithValue(() => Random(0)),
        browseEmptyRetryDelaysProvider.overrideWithValue(const []),
      ],
    );
    addTearDown(() {
      listen.dispose();
      container.dispose();
    });
    container
        .read(browseOrderPreferenceProvider.notifier)
        .setPreference(OrderPolicy.newestFirst);
    container.read(browseChromeStateProvider.notifier).startEphemeralPool(
      SourcePoolDefinition(
        id: 'pool',
        persistencePolicy: PersistencePolicy.ephemeral,
        orderedSourceReferences: [albumA, albumB],
      ),
    );
    await container.read(browseSessionProvider.future);

    final result = await container.read(browseListenSessionProvider.notifier).enter(
      repeatOne: false,
      order: OrderPolicy.newestFirst,
      fallbackTitle: 'Video',
    );
    expect(result, BrowseListenEnterResult.readFailed);
    final err = container.read(browseSessionProvider).error as BrowseListResetFailure;
    expect(err.enterListenIntent, isTrue);
  });

  test('T-40.3-14 Android capabilities issue no Listen calls', () async {
    final rig = _Rig(capabilities: PlatformCapabilities.android);
    await rig.loadAlbum();
    expect(await rig.enter(), BrowseListenEnterResult.unsupported);
    expect(
      await rig.listenSession.exit(mode: ListenExitMode.discard),
      BrowseListenExitResultKind.unsupported,
    );
    expect(rig.listen.calls, isEmpty);
  });

  test('T-40.3-15 Videos source does not resolve Videos twice', () async {
    final rig = _Rig(videosIds: const ['v1', 'v2']);
    await rig.loadVideosSource();
    final before = rig.sources.resolveCalls;
    await rig.enter();
    await rig.settle();
    expect(rig.sources.resolveCalls, before + 1);
  });

  test('T-40.3-16 origin change issues discard before restart load', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    await rig.enter();
    await rig.settle();
    final owned = rig.listenState.ownedSessionId!;

    final hold = Completer<void>();
    var exitBeforeLoad = false;
    rig.sources.beforeEachResolve = (call) async {
      exitBeforeLoad = rig.listen.exits.any(
        (e) => e.$1 == owned && e.$2 == ListenExitMode.discard,
      );
      await hold.future;
    };

    rig.container
        .read(browseChromeStateProvider.notifier)
        .selectBuiltIn(SourceReference.all);
    expect(
      rig.listen.exits.any(
        (e) => e.$1 == owned && e.$2 == ListenExitMode.discard,
      ),
      isTrue,
    );
    hold.complete();
    await rig.settle();
    expect(exitBeforeLoad, isTrue);
  });

  test('T-40.3-17 Cap 38 plain reset unchanged', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    expect(
      await rig.container.read(browseListResetProvider.notifier).start(),
      BrowseListResetOutcome.completed,
    );
    expect(rig.listen.calls, isEmpty);
  });

  test('T-40.3-18 notePauseTap during awaitingPlan sets wantsPlay false',
      () async {
    final rig = _Rig();
    await rig.loadAlbum();
    final videosHold = Completer<void>();
    rig.sources.beforeEachResolve = (call) async {
      if (rig.sources.resolveHistory[call] == SourceReference.videos) {
        await videosHold.future;
      }
    };
    final future = rig.enter();
    await rig.settle();
    for (var i = 0; i < 80 && rig.listenState.phase != BrowseListenPhase.awaitingPlan; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    rig.listenSession.notePauseTap();
    videosHold.complete();
    expect(await future, BrowseListenEnterResult.entered);
    expect(rig.listen.debugState.wantsPlay, isFalse);
    expect(rig.listen.calls, contains('pause'));
  });

  test('T-40.3-19 notePauseTap during arming pauses after arm', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    final armHold = Completer<void>();
    rig.listen.armHold = armHold;
    final future = rig.enter();
    await rig.settle();
    expect(rig.listenState.phase, BrowseListenPhase.arming);
    rig.listenSession.notePauseTap();
    armHold.complete();
    expect(await future, BrowseListenEnterResult.entered);
    expect(rig.listen.debugState.wantsPlay, isFalse);
  });

  test('T-40.3-20 double exit restores only once', () async {
    final rig = _Rig(
      allIds: const ['v1', 'p1', 'v2'],
      videosIds: const ['v1', 'v2'],
    );
    await rig.loadAlbum();
    await rig.enter();
    await rig.settle();
    rig.listen.debugSetCurrentAsset('v2', wantsPlay: true);

    final first = rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff);
    final second = rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff);
    expect(await first, BrowseListenExitResultKind.exited);
    expect(await second, BrowseListenExitResultKind.ignored);
    expect(rig.screenIds, ['v1', 'p1', 'v2']);
    expect(rig.container.read(mainBrowseFeedIndexProvider), 2);
  });

  test('T-40.3-21 enterFailed restores full pool at index 0 and releases lock',
      () async {
    final rig = _Rig(
      allIds: const ['v1', 'p1', 'v2'],
      videosIds: const ['v1', 'v2'],
    );
    await rig.loadAlbum();
    rig.listen.enterThrowsInvalidPlan = true;

    expect(await rig.enter(), BrowseListenEnterResult.enterFailed);
    expect(rig.screenIds, ['v1', 'p1', 'v2']);
    expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
    expect(rig.bypass, isNull);
    expect(rig.container.read(playbackCoordinatorProvider).isListenHeld, isFalse);
    expect(rig.listenState.phase, BrowseListenPhase.off);
  });

  test('T-40.3-22 leaveBrowse arming + pauseIntent sets pause without list change',
      () async {
    final rig = _Rig();
    await rig.loadAlbum();
    final before = List<String>.from(rig.screenIds);
    final armHold = Completer<void>();
    rig.listen.armHold = armHold;
    final future = rig.enter();
    await rig.settle();
    await rig.listenSession.leaveBrowse(pauseIntent: true);
    armHold.complete();
    expect(await future, BrowseListenEnterResult.cancelled);
    expect(rig.screenIds, before);
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isFalse,
    );
  });

  test('T-40.3-23 Retry after Videos failure succeeds', () async {
    final rig = _Rig();
    await rig.loadAlbum();
    rig.failing.add(SourceReference.videos);
    await rig.enter(repeatOne: true);
    final err =
        rig.container.read(browseSessionProvider).error as BrowseListResetFailure;
    rig.failing.clear();
    expect(
      await rig.listenSession.retryEnter(
        repeatOne: err.repeatOne!,
        order: OrderPolicy.newestFirst,
        fallbackTitle: 'Video',
      ),
      BrowseListenEnterResult.entered,
    );
  });

  test(
    'T-40.3-24 access-scope notify discards Listen, releases hold, clears bypass',
    () async {
      final rig = _Rig();
      await rig.loadAlbum();
      await rig.enter();
      await rig.settle();
      final owned = rig.listenState.ownedSessionId!;
      expect(rig.bypass, isNotNull);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isTrue,
      );

      // Ensure authority listen is registered.
      expect(rig.container.read(accessScopeAuthorityProvider), isNull);
      rig.container
          .read(accessScopeAuthorityProvider.notifier)
          .notifyAccessScopePossiblyChanged();
      await rig.settle();
      for (var i = 0; i < 80; i++) {
        if (rig.listen.exits.any(
          (e) => e.$1 == owned && e.$2 == ListenExitMode.discard,
        )) {
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }

      expect(
        rig.listen.exits.any(
          (e) => e.$1 == owned && e.$2 == ListenExitMode.discard,
        ),
        isTrue,
      );
      expect(rig.container.read(playbackCoordinatorProvider).isListenHeld, isFalse);
      expect(rig.bypass, isNull);
      expect(rig.listenState.phase, BrowseListenPhase.off);
    },
  );

  test(
    'T-40.3-25 leaveBrowse during enterListen restores list and keeps hold',
    () async {
      final rig = _Rig(
        allIds: const ['v1', 'p1', 'v2'],
        videosIds: const ['v1', 'v2'],
        order: OrderPolicy.newestFirst,
      );
      await rig.loadAlbum();
      final enterHold = Completer<void>();
      rig.listen.enterHold = enterHold;

      final future = rig.enter();
      await rig.settle();
      for (var i = 0; i < 80 && !rig.listen.calls.contains('enter'); i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(rig.listen.calls, contains('enter'));
      expect(rig.listenState.phase, BrowseListenPhase.awaitingPlan);

      expect(
        await rig.listenSession.leaveBrowse(pauseIntent: false),
        BrowseListenExitResultKind.exited,
      );
      expect(rig.screenIds, ['v1', 'p1', 'v2']);
      expect(rig.listenState.phase, BrowseListenPhase.off);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isTrue,
      );

      enterHold.complete();
      expect(await future, BrowseListenEnterResult.cancelled);
      expect(rig.screenIds, ['v1', 'p1', 'v2']);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isTrue,
      );
      expect(rig.listenState.phase, BrowseListenPhase.off);
    },
  );

  test(
    'T-40.3-26 restart supersedes enterListen throw without enterFailed restore',
    () async {
      final rig = _Rig(
        allIds: const ['v1', 'p1', 'v2'],
        videosIds: const ['v1', 'v2'],
      );
      await rig.loadAlbum();
      final enterHold = Completer<void>();
      rig.listen.enterHold = enterHold;
      rig.listen.enterThrowsInvalidPlan = true;

      final future = rig.enter();
      await rig.settle();
      for (var i = 0; i < 80 && !rig.listen.calls.contains('enter'); i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(rig.listen.calls, contains('enter'));

      final restart = rig.container
          .read(browseSessionProvider.notifier)
          .restartSession();
      await rig.settle();
      expect(rig.listenState.phase, BrowseListenPhase.off);
      expect(rig.bypass, isNull);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isFalse,
      );

      enterHold.complete();
      expect(await future, BrowseListenEnterResult.cancelled);
      await restart;
      await rig.settle();

      // Restart published All/album list — not enterFailed restore at index 0
      // from the Listen bypass (bypass was cleared before enter threw).
      expect(rig.bypass, isNull);
      expect(rig.listenState.phase, BrowseListenPhase.off);
      expect(rig.listenState.lastFailure, isNull);
      expect(rig.screenIds, isNotEmpty);
    },
  );

  test(
    'T-40.3-27 mid-Listen arming leaveBrowse restores full pool at on-screen item',
    () async {
      final rig = _Rig(
        allIds: const ['v1', 'p1', 'v2'],
        videosIds: const ['v1', 'v2'],
        order: OrderPolicy.newestFirst,
      );
      await rig.loadAlbum();
      await rig.enter();
      await rig.settle();
      expect(rig.screenIds, ['v1', 'v2']);
      rig.container.read(mainBrowseFeedIndexProvider.notifier).setIndex(1);
      expect(rig.screenIds[1], 'v2');

      final armHold = Completer<void>();
      rig.listen.armHold = armHold;
      final future = rig.enter();
      await rig.settle();
      expect(rig.listenState.phase, BrowseListenPhase.arming);

      expect(
        await rig.listenSession.leaveBrowse(pauseIntent: false),
        BrowseListenExitResultKind.exited,
      );
      armHold.complete();
      expect(await future, BrowseListenEnterResult.cancelled);

      expect(rig.screenIds, ['v1', 'p1', 'v2']);
      expect(rig.container.read(mainBrowseFeedIndexProvider), 2);
      expect(rig.bypass, isNull);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isFalse,
      );
      expect(rig.listenState.phase, BrowseListenPhase.off);
    },
  );

  test(
    'T-40.3-28 exit ignored while mid-Listen reset is still reading',
    () async {
      final rig = _Rig();
      await rig.loadAlbum();
      await rig.enter();
      await rig.settle();

      final videosHold = Completer<void>();
      var seenVideos = false;
      rig.sources.beforeEachResolve = (call) async {
        final reference = rig.sources.resolveHistory[call];
        if (reference == SourceReference.videos) {
          seenVideos = true;
          await videosHold.future;
        }
      };

      final future = rig.enter();
      await rig.settle();
      for (var i = 0; i < 80 && !seenVideos; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(seenVideos, isTrue);
      expect(rig.listenState.phase, BrowseListenPhase.awaitingPlan);

      expect(
        await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff),
        BrowseListenExitResultKind.ignored,
      );

      videosHold.complete();
      expect(await future, BrowseListenEnterResult.entered);
      expect(rig.listenState.phase, BrowseListenPhase.on);
    },
  );

  test(
    'T-40.3-29 restore exit keeps Listen hold for Feed post-frame release',
    () async {
      final rig = _Rig(
        allIds: const ['v1', 'p1', 'v2'],
        videosIds: const ['v1', 'v2'],
      );
      await rig.loadAlbum();
      await rig.enter();
      await rig.settle();
      rig.listen.debugSetCurrentAsset('v2', wantsPlay: true);

      expect(
        await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff),
        BrowseListenExitResultKind.exited,
      );
      expect(rig.listenState.phase, BrowseListenPhase.off);
      expect(rig.screenIds, ['v1', 'p1', 'v2']);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isTrue,
      );
    },
  );

  test(
    'T-40.3-30 restart after restore exit still releases the Listen hold',
    () async {
      final rig = _Rig(
        allIds: const ['v1', 'p1', 'v2'],
        videosIds: const ['v1', 'v2'],
      );
      await rig.loadAlbum();
      await rig.enter();
      await rig.settle();
      rig.listen.debugSetCurrentAsset('v2', wantsPlay: true);
      await rig.listenSession.exit(mode: ListenExitMode.continueAndHandoff);
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isTrue,
      );

      await rig.container.read(browseSessionProvider.notifier).restartSession();
      await rig.settle();
      expect(
        rig.container.read(playbackCoordinatorProvider).isListenHeld,
        isFalse,
      );
      expect(rig.listenState.phase, BrowseListenPhase.off);
    },
  );
}
