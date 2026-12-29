import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/browse/process_soft_deleted_asset_ids.dart';
import 'package:waketok/core/errors/app_error.dart';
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
import '../../library_smoke/fake_playback_repository.dart';

/// Cap 38.2: list reset controller + Session path, without a Feed.

const _albumA = SourceReference(kind: AssetSourceKind.album, id: 'A');
const _albumB = SourceReference(kind: AssetSourceKind.album, id: 'B');

final _refProvider = Provider<Ref>((ref) => ref);

class _Rig {
  _Rig({
    List<String> allIds = const ['a', 'b', 'c'],
    List<Duration> emptyRetryDelays = const [],
    OrderPolicy? order = OrderPolicy.newestFirst,
  }) : sources = FakeAssetSourceRepository(
         allIds: allIds,
         photosIds: const ['p1', 'p2'],
         albumResolveIds: const {
           'A': ['a', 'c'],
           'B': ['b', 'd'],
         },
       ) {
    var seed = 0;
    container = ProviderContainer(
      overrides: [
        assetSourceRepositoryProvider.overrideWithValue(sources),
        playbackRepositoryProvider.overrideWithValue(playback),
        browseShuffleRandomFactoryProvider.overrideWithValue(
          () => Random(seed++),
        ),
        browseEmptyRetryDelaysProvider.overrideWithValue(emptyRetryDelays),
      ],
    );
    sources.beforeEachResolve = (call) async {
      final reference = sources.resolveHistory[call];
      await holds[call]?.future;
      if (failing.contains(reference)) {
        throw PlatformException(code: AppError.unknown.name);
      }
      if (unavailable.contains(reference)) {
        throw PlatformException(code: AppError.albumUnavailable.name);
      }
    };
    if (order != null) {
      container
          .read(browseOrderPreferenceProvider.notifier)
          .setPreference(order);
    }
    addTearDown(container.dispose);
  }

  final FakeAssetSourceRepository sources;
  final playback = FakePlaybackRepository();
  final holds = <int, Completer<void>>{};
  final failing = <SourceReference>{};
  final unavailable = <SourceReference>{};
  late final ProviderContainer container;

  Completer<void> holdNextRead() =>
      holds[sources.resolveCalls] = Completer<void>();

  BrowseListResetNotifier get reset =>
      container.read(browseListResetProvider.notifier);
  BrowseListResetState get resetState =>
      container.read(browseListResetProvider);
  AsyncValue<BrowseSessionView> get session =>
      container.read(browseSessionProvider);
  List<String> get ids => session.requireValue.orderedAssetIds;
  Object get cacheToken =>
      container.read(browseSnapshotCacheProvider.notifier).token;
  bool get held => container.read(playbackCoordinatorProvider).isListResetHeld;

  Future<void> load() => container.read(browseSessionProvider.future);

  Future<void> loadPool() async {
    container
        .read(browseChromeStateProvider.notifier)
        .startEphemeralPool(
          SourcePoolDefinition(
            id: 'pool',
            persistencePolicy: PersistencePolicy.ephemeral,
            orderedSourceReferences: const [_albumA, _albumB],
          ),
        );
    await load();
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('T-38.2-1 the tap keeps the old list and index', () async {
    final rig = _Rig();
    await rig.load();
    rig.container.read(mainBrowseFeedIndexProvider.notifier).setIndex(2);
    final before = rig.session;
    final token = rig.cacheToken;
    final hold = rig.holdNextRead();

    final done = rig.reset.start();
    expect(rig.resetState.active, isTrue);
    expect(rig.resetState.showWait, isFalse);
    expect(rig.playback.calls, ['pause']);
    expect(rig.cacheToken, isNot(same(token)));
    await _settle();
    expect(rig.session, same(before));
    expect(rig.container.read(mainBrowseFeedIndexProvider), 2);

    hold.complete();
    expect(await done, BrowseListResetOutcome.completed);
    expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
    expect(
      rig.session.requireValue.roundEpoch,
      before.requireValue.roundEpoch + 1,
    );
    expect(rig.resetState.active, isFalse);
    expect(rig.playback.calls, contains('clearPlaybackPool'));
    expect(rig.held, isTrue, reason: 'held until the Feed activates');
  });

  test('T-38.2-2 one library read; each order starts over', () async {
    for (final (order, first) in [
      (OrderPolicy.newestFirst, 'a'),
      (OrderPolicy.oldestFirst, 'c'),
    ]) {
      final rig = _Rig(order: order);
      await rig.load();
      final reads = rig.sources.resolveCalls;
      await rig.reset.start();
      expect(rig.sources.resolveCalls, reads + 1);
      expect(rig.ids.first, first);
    }

    final many = [for (var i = 0; i < 30; i++) 'i$i'];
    final rig = _Rig(allIds: many, order: OrderPolicy.shuffle);
    await rig.load();
    final first = rig.ids;
    await rig.reset.start();
    expect(rig.ids, isNot(first));
    expect(rig.ids.toSet(), first.toSet());
  });

  test('T-38.2-3 new assets appear; soft-deleted ones do not', () async {
    final rig = _Rig();
    await rig.load();
    rig.container.read(processSoftDeletedAssetIdsProvider.notifier).add('b');
    rig.sources.allIds = const ['new', 'a', 'b', 'c'];
    await rig.reset.start();
    expect(rig.ids, ['new', 'a', 'c']);
    expect(rig.container.read(processSoftDeletedAssetIdsProvider), {'b'});
  });

  group('T-38.2-4 a late older request does not replace the new list', () {
    Future<void> expectNewListStays(
      _Rig rig,
      Completer<void> oldRead,
      List<String> expected,
    ) async {
      expect(await rig.reset.start(), BrowseListResetOutcome.completed);
      expect(rig.ids, expected);
      final session = rig.session;
      final cache = rig.container.read(browseSnapshotCacheProvider);
      oldRead.complete();
      await _settle();
      expect(rig.session, same(session));
      expect(rig.container.read(browseSnapshotCacheProvider), same(cache));
    }

    test('first build', () async {
      final rig = _Rig();
      final oldRead = rig.holdNextRead();
      rig.sources.allIdsForCall = (call) => call == 0 ? ['old'] : ['new'];
      rig.container.listen(browseSessionProvider, (_, _) {});
      await _settle();
      await expectNewListStays(rig, oldRead, ['new']);
    });

    test('access rebuild', () async {
      final rig = _Rig();
      await rig.load();
      rig.sources.allIdsForCall = (call) => call == 1 ? ['old'] : ['new'];
      final oldRead = rig.holdNextRead();
      rig.container.read(browseSnapshotCacheProvider.notifier).clear();
      unawaited(
        rig.container.read(browseSessionProvider.notifier).restartSession(),
      );
      await _settle();
      await expectNewListStays(rig, oldRead, ['new']);
    });

    test('empty retry', () async {
      final rig = _Rig(
        allIds: const [],
        emptyRetryDelays: const [Duration.zero],
      );
      rig.sources.allIdsForCall = (call) => switch (call) {
        0 => const <String>[],
        1 => const ['old'],
        _ => const ['new'],
      };
      final oldRead = rig.holds[1] = Completer<void>();
      rig.container.listen(browseSessionProvider, (_, _) {});
      await _settle();
      expect(rig.sources.resolveCalls, 2);
      await expectNewListStays(rig, oldRead, ['new']);
    });

    test('All prefetch', () async {
      final rig = _Rig(order: OrderPolicy.shuffle);
      await rig.loadPool();
      rig.container
          .read(browseOrderPreferenceProvider.notifier)
          .setPreference(OrderPolicy.newestFirst);
      final prefetch = rig.sources.resolveCalls;
      rig.sources.allIdsForCall = (call) =>
          call == prefetch ? ['a', 'b', 'c', 'd'] : ['d', 'c', 'b', 'a'];
      final oldRead = rig.holdNextRead();
      unawaited(
        ensureBrowseAllSnapshotCached(rig.container.read(_refProvider)),
      );
      await _settle();
      await expectNewListStays(rig, oldRead, ['d', 'c', 'b', 'a']);
    });

    test('order change waiting for All', () async {
      final rig = _Rig(order: OrderPolicy.shuffle);
      await rig.loadPool();
      final waiting = rig.sources.resolveCalls;
      rig.sources.allIdsForCall = (call) =>
          call == waiting ? ['a', 'b', 'c', 'd'] : ['d', 'c', 'b', 'a'];
      final oldRead = rig.holdNextRead();
      unawaited(
        rig.container
            .read(browseSessionProvider.notifier)
            .applyConfirmedOrderPreference(OrderPolicy.newestFirst),
      );
      await _settle();
      // Already confirmed, so the reset uses it.
      await expectNewListStays(rig, oldRead, ['d', 'c', 'b', 'a']);
    });
  });

  test('T-38.2-5 switching source ends the reset without its read', () async {
    final rig = _Rig();
    await rig.load();
    final stuck = rig.holdNextRead();
    final done = rig.reset.start();
    rig.container
        .read(browseChromeStateProvider.notifier)
        .selectBuiltIn(SourceReference.photos);

    expect(await done, BrowseListResetOutcome.superseded);
    expect(rig.resetState.active, isFalse);
    expect(rig.held, isFalse);
    await _settle();
    expect(rig.ids, ['p1', 'p2']);
    stuck.complete();
    await _settle();
    expect(rig.ids, ['p1', 'p2']);
  });

  test('T-38.2-5b invalidating the Session also ends the reset', () async {
    final rig = _Rig();
    await rig.load();
    rig.container.listen(browseSessionProvider, (_, _) {});
    final stuck = rig.holdNextRead();
    final done = rig.reset.start();
    rig.container.invalidate(browseSessionProvider);
    expect(await done, BrowseListResetOutcome.superseded);
    expect(rig.held, isFalse);
    stuck.complete();
    await _settle();
    expect(rig.ids, ['a', 'b', 'c']);
  });

  test('T-38.2-6 repeated start joins the running reset', () async {
    final rig = _Rig();
    await rig.load();
    final reads = rig.sources.resolveCalls;
    final first = rig.reset.start();
    expect(rig.reset.start(), same(first));
    await first;
    expect(rig.sources.resolveCalls, reads + 1);
    await rig.reset.start();
    expect(rig.sources.resolveCalls, reads + 2);
  });

  group('T-38.2-7 results', () {
    test('read failure keeps the order and empties the cache', () async {
      final rig = _Rig(order: OrderPolicy.oldestFirst);
      await rig.load();
      rig.container.read(mainBrowseFeedIndexProvider.notifier).setIndex(1);
      rig.failing.add(SourceReference.all);
      expect(await rig.reset.start(), BrowseListResetOutcome.failed);
      expect(rig.session.error, isA<BrowseListResetFailure>());
      expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
      expect(rig.container.read(browseSnapshotCacheProvider), isEmpty);
      expect(
        rig.container.read(browseOrderPreferenceProvider),
        OrderPolicy.oldestFirst,
      );
      expect(rig.held, isFalse);

      rig.failing.clear();
      expect(await rig.reset.start(), BrowseListResetOutcome.completed);
      expect(rig.ids, ['c', 'b', 'a']);
    });

    test('no content with an unavailable source is a failure', () async {
      final rig = _Rig(emptyRetryDelays: const [Duration.zero]);
      await rig.loadPool();
      rig.unavailable.addAll([_albumA, _albumB]);
      final reads = rig.sources.resolveCalls;
      expect(await rig.reset.start(), BrowseListResetOutcome.failed);
      expect(rig.session.error, isA<BrowseListResetFailure>());
      expect(rig.sources.resolveCalls, reads + 2, reason: 'no empty retry');
    });

    test('an empty list completes after the existing retries', () async {
      final rig = _Rig(emptyRetryDelays: const [Duration.zero, Duration.zero]);
      await rig.load();
      rig.sources.allIds = const [];
      final reads = rig.sources.resolveCalls;
      expect(await rig.reset.start(), BrowseListResetOutcome.completed);
      expect(rig.ids, isEmpty);
      expect(rig.sources.resolveCalls, reads + 3);
      expect(rig.held, isFalse);
    });

    test('a partly failed pool uses what could be read', () async {
      final rig = _Rig(allIds: const ['d', 'c', 'b', 'a']);
      await rig.loadPool();
      rig.unavailable.add(_albumA);
      expect(await rig.reset.start(), BrowseListResetOutcome.completed);
      expect(rig.ids, ['d', 'b']);
    });
  });

  test(
    'T-38.2-8 missing All ranks fail a reset but not a normal load',
    () async {
      final rig = _Rig(allIds: const ['d', 'c', 'b', 'a']);
      rig.failing.add(SourceReference.all);
      await rig.loadPool();
      expect(rig.ids, ['a', 'c', 'b', 'd'], reason: 'source order');

      expect(await rig.reset.start(), BrowseListResetOutcome.failed);
      expect(rig.session.error, isA<BrowseListResetFailure>());

      rig.failing.clear();
      final reads = rig.sources.resolveCalls;
      expect(await rig.reset.start(), BrowseListResetOutcome.completed);
      expect(rig.ids, ['d', 'c', 'b', 'a']);
      expect(rig.sources.resolveCalls, reads + 3);
    },
  );

  testWidgets('T-38.2-10 the wait starts after 0.3 seconds', (tester) async {
    final rig = _Rig();
    await rig.load();

    var hold = rig.holdNextRead();
    var done = rig.reset.start();
    await tester.pump(const Duration(milliseconds: 290));
    expect(rig.resetState.showWait, isFalse);
    hold.complete();
    await done;
    await tester.pump(const Duration(seconds: 1));
    expect(rig.resetState.showWait, isFalse);

    hold = rig.holdNextRead();
    done = rig.reset.start();
    await tester.pump(const Duration(milliseconds: 290));
    expect(rig.resetState.showWait, isFalse);
    rig.playback.calls.clear();
    await tester.pump(const Duration(milliseconds: 11));
    expect(rig.resetState.showWait, isTrue);
    expect(rig.playback.calls, ['clearPlaybackPool']);
    hold.complete();
    await done;
    expect(rig.resetState.showWait, isFalse);

    hold = rig.holdNextRead();
    done = rig.reset.start(showWaitImmediately: true);
    expect(rig.resetState.showWait, isTrue);
    hold.complete();
    await done;
  });

  test('a cover opened during the reset is recorded as a pause', () async {
    final rig = _Rig();
    await rig.load();
    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    rig.container.read(browseCoveringRouteOpenProvider.notifier).setOpen(true);
    expect(rig.resetState.pausedByUser, isTrue);
    hold.complete();
    await done;
    expect(
      rig.container.read(playbackCoordinatorProvider).userIntentWantsPlay,
      isFalse,
    );
    expect(rig.resetState.pausedByUser, isFalse);
  });
}
