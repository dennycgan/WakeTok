import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/persistence_policy.dart';
import 'package:waketok/domain/source/resolved_source.dart';
import 'package:waketok/domain/source/source_pool_definition.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../features/authorization/permission_ui_test_harness.dart';

Future<void> _yieldUntil(bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    if (condition()) {
      return;
    }
    await Future<void>.delayed(Duration.zero);
  }
  fail('timed out waiting for condition');
}

class _ControllableResolveRepository extends FakeAssetSourceRepository {
  _ControllableResolveRepository({
    super.allIds = const ['a1', 'a2'],
    super.photosIds = const ['p1', 'p2'],
    super.videosIds = const ['v1', 'v2'],
    this.onResolve,
  });

  Future<ResolvedSource> Function(SourceReference reference)? onResolve;

  @override
  Future<ResolvedSource> resolve(SourceReference reference) {
    if (onResolve != null) {
      resolveCalls += 1;
      return onResolve!(reference);
    }
    return super.resolve(reference);
  }
}

void main() {
  group('Browse session libraryState check and stale write-back guard', () {
    test(
      'unchanged libraryState keeps cache; changed libraryState clears cache and reloads',
      () async {
        var libraryState = 'v1';
        var readerCalls = 0;
        var allIds = ['a1', 'a2'];

        final fake = _ControllableResolveRepository(
          onResolve: (ref) async {
            if (ref == SourceReference.all) {
              return ResolvedSource(sourceId: ref.id, assetIdentifiers: allIds);
            }
            return ResolvedSource(sourceId: ref.id, assetIdentifiers: const ['p1']);
          },
        );

        final container = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(fake),
            browseShuffleRandomFactoryProvider.overrideWith((ref) => () => Random(0)),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
            browseLibraryStateReaderProvider.overrideWithValue(() async {
              readerCalls += 1;
              return libraryState;
            }),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(browseSessionProvider, (_, _) {});
        addTearDown(sub.close);

        final first = await container.read(browseSessionProvider.future);
        expect(first.session.snapshot.coalescedAssetIds, ['a1', 'a2']);
        expect(readerCalls, 1);
        expect(fake.resolveCalls, 1);

        // Restart with unchanged state: cache hit, no re-resolve.
        await container.read(browseSessionProvider.notifier).restartSession();
        expect(readerCalls, 2);
        expect(fake.resolveCalls, 1);

        // Change libraryState: cache cleared, reloads fresh IDs.
        libraryState = 'v2';
        allIds = ['a1', 'a2', 'a3'];
        await container.read(browseSessionProvider.notifier).restartSession();
        expect(readerCalls, 3);
        expect(fake.resolveCalls, 2);
        expect(
          container.read(browseSessionProvider).requireValue.session.snapshot.coalescedAssetIds,
          ['a1', 'a2', 'a3'],
        );
      },
    );

    test(
      'stale in-flight resolve cannot write back after cache clear (both _snapshotFor and ensureBrowseAllSnapshotCached)',
      () async {
        final stalePhotos = Completer<ResolvedSource>();
        final staleAll = Completer<ResolvedSource>();
        var allCall = 0;

        final fake = _ControllableResolveRepository(
          onResolve: (ref) {
            if (ref == SourceReference.photos) {
              return stalePhotos.future;
            }
            if (ref == SourceReference.all) {
              allCall += 1;
              if (allCall == 1) {
                return staleAll.future;
              }
              return Future<ResolvedSource>.value(
                ResolvedSource(sourceId: ref.id, assetIdentifiers: const ['new-all']),
              );
            }
            return Future<ResolvedSource>.value(
              ResolvedSource(sourceId: ref.id, assetIdentifiers: const ['v1']),
            );
          },
        );

        final container = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(fake),
            browseShuffleRandomFactoryProvider.overrideWith((ref) => () => Random(0)),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
            photosAuthorizationRepositoryProvider.overrideWithValue(
              ControllablePhotosAuthorizationRepository(PhotosAccess.full),
            ),
          ],
        );
        addTearDown(container.dispose);

        // Start All prefetch in flight (token T0) + Photos session load in flight (token T0).
        container.read(browseChromeStateProvider.notifier).selectBuiltIn(SourceReference.photos);
        final sub = container.listen(browseSessionProvider, (_, _) {});
        addTearDown(sub.close);
        final prefetchSub = container.listen(browseAllPrefetchBinderProvider, (_, _) {});
        addTearDown(prefetchSub.close);

        await _yieldUntil(() => fake.resolveCalls >= 2);

        // Clear cache while both resolves are in flight -> token advances to T1.
        container.read(browseSnapshotCacheProvider.notifier).clear();

        // While staleAll is still pending, request All again: must start a new
        // resolve rather than reusing the pre-clear in-flight Future, and cache
        // the fresh ['new-all'] snapshot.
        final freshAllProvider = FutureProvider((ref) {
          return ensureBrowseAllSnapshotCached(ref);
        });
        final freshAll = await container.read(freshAllProvider.future);
        expect(allCall, 2);
        expect(freshAll?.coalescedAssetIds, ['new-all']);
        expect(
          container
              .read(browseSnapshotCacheProvider)[
                BrowseSnapshotCache.keyFor(SourceReference.all)
              ]
              ?.coalescedAssetIds,
          ['new-all'],
        );

        // Complete both stale resolves: Photos stays uncached and All stays
        // ['new-all'] rather than being overwritten by ['stale-all'].
        stalePhotos.complete(
          ResolvedSource(sourceId: SourceReference.photos.id, assetIdentifiers: const ['stale-p']),
        );
        staleAll.complete(
          ResolvedSource(sourceId: SourceReference.all.id, assetIdentifiers: const ['stale-all']),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final cache = container.read(browseSnapshotCacheProvider);
        expect(cache[BrowseSnapshotCache.keyFor(SourceReference.photos)], isNull);
        expect(
          cache[BrowseSnapshotCache.keyFor(SourceReference.all)]?.coalescedAssetIds,
          ['new-all'],
        );
      },
    );

    test(
      'superseded resolve STILL caches when cache token did not change, without overwriting newer active session',
      () async {
        final slowPhotos = Completer<ResolvedSource>();
        final fake = _ControllableResolveRepository(
          onResolve: (ref) {
            if (ref == SourceReference.photos) {
              return slowPhotos.future;
            }
            return Future<ResolvedSource>.value(
              ResolvedSource(sourceId: ref.id, assetIdentifiers: const ['v1', 'v2']),
            );
          },
        );

        final container = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(fake),
            browseShuffleRandomFactoryProvider.overrideWith((ref) => () => Random(0)),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
          ],
        );
        addTearDown(container.dispose);

        container.read(browseChromeStateProvider.notifier).selectBuiltIn(SourceReference.photos);
        final sub = container.listen(browseSessionProvider, (_, _) {});
        addTearDown(sub.close);
        await _yieldUntil(() => fake.resolveCalls == 1);

        // Switch to Videos before Photos finishes (no cache clear -> same token).
        container.read(browseChromeStateProvider.notifier).selectBuiltIn(SourceReference.videos);
        await _yieldUntil(
          () => container.read(browseSessionProvider).asData?.value.session.snapshot.coalescedAssetIds.firstOrNull == 'v1',
        );

        // Now Photos finishes: must populate cache for Photos, while active session stays Videos.
        slowPhotos.complete(
          ResolvedSource(sourceId: SourceReference.photos.id, assetIdentifiers: const ['p1', 'p2']),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        final cache = container.read(browseSnapshotCacheProvider);
        expect(
          cache[BrowseSnapshotCache.keyFor(SourceReference.photos)]?.coalescedAssetIds,
          ['p1', 'p2'],
        );
        expect(
          container.read(browseSessionProvider).requireValue.session.snapshot.coalescedAssetIds,
          ['v1', 'v2'],
        );
      },
    );

    test(
      'libraryState failure keeps cache, does not block load, and next success detects change',
      () async {
        var shouldThrow = false;
        var libraryState = 'v1';
        var allIds = ['a1'];
        final fake = _ControllableResolveRepository(
          onResolve: (ref) async =>
              ResolvedSource(sourceId: ref.id, assetIdentifiers: allIds),
        );

        final container = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(fake),
            browseShuffleRandomFactoryProvider.overrideWith((ref) => () => Random(0)),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
            browseLibraryStateReaderProvider.overrideWithValue(() async {
              if (shouldThrow) {
                throw StateError('unregistered');
              }
              return libraryState;
            }),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(browseSessionProvider, (_, _) {});
        addTearDown(sub.close);
        await container.read(browseSessionProvider.future);
        expect(fake.resolveCalls, 1);

        // Reader throws: keeps cache and does not fail session.
        shouldThrow = true;
        await container.read(browseSessionProvider.notifier).restartSession();
        expect(fake.resolveCalls, 1);
        expect(
          container.read(browseSessionProvider).requireValue.session.snapshot.coalescedAssetIds,
          ['a1'],
        );

        // Next successful read with changed state clears cache and reloads.
        shouldThrow = false;
        libraryState = 'v2';
        allIds = ['a1', 'a2'];
        await container.read(browseSessionProvider.notifier).restartSession();
        expect(fake.resolveCalls, 2);
        expect(
          container.read(browseSessionProvider).requireValue.session.snapshot.coalescedAssetIds,
          ['a1', 'a2'],
        );
      },
    );

    test(
      'concurrent libraryState reads coalesce to one call, and order switch / reshuffle do not call reader',
      () async {
        final readerCompleter = Completer<String>();
        var readerCalls = 0;
        final fake = _ControllableResolveRepository(
          allIds: const ['a1', 'a2', 'a3'],
          photosIds: const ['a1', 'a2'],
          videosIds: const ['a3'],
        );
        final container = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(fake),
            browseShuffleRandomFactoryProvider.overrideWith((ref) => () => Random(0)),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
            photosAuthorizationRepositoryProvider.overrideWithValue(
              ControllablePhotosAuthorizationRepository(PhotosAccess.full),
            ),
            browseLibraryStateReaderProvider.overrideWithValue(() {
              readerCalls += 1;
              if (!readerCompleter.isCompleted) {
                return readerCompleter.future;
              }
              return Future<String>.value('s1');
            }),
          ],
        );
        addTearDown(container.dispose);

        // Multi-source pool so switching order calls ensureBrowseAllSnapshotCached.
        container.read(browseChromeStateProvider.notifier).startEphemeralPool(
          SourcePoolDefinition(
            id: 'temp-1',
            persistencePolicy: PersistencePolicy.ephemeral,
            orderedSourceReferences: const [
              SourceReference.photos,
              SourceReference.videos,
            ],
          ),
        );

        final sessionSub = container.listen(browseSessionProvider, (_, _) {});
        addTearDown(sessionSub.close);
        final prefetchSub = container.listen(browseAllPrefetchBinderProvider, (_, _) {});
        addTearDown(prefetchSub.close);

        await _yieldUntil(() => readerCalls == 1);
        readerCompleter.complete('s1');
        await container.read(browseSessionProvider.future);
        expect(readerCalls, 1);

        // Order switch and reshuffle must NOT read libraryState.
        await container
            .read(browseSessionProvider.notifier)
            .applyConfirmedOrderPreference(OrderPolicy.newestFirst);
        container.read(browseSessionProvider.notifier).advanceToNextRound();
        expect(readerCalls, 1);
      },
    );

    test(
      'container disposal and rapid origin switching during await reader() do not throw or overwrite newer session',
      () async {
        // Case 1: container disposed while awaiting reader().
        final disposedReader = Completer<String>();
        final disposedContainer = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(
              FakeAssetSourceRepository(allIds: const ['a1']),
            ),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
            browseLibraryStateReaderProvider.overrideWithValue(
              () => disposedReader.future,
            ),
          ],
        );
        final sub1 = disposedContainer.listen(browseSessionProvider, (_, _) {});
        await Future<void>.delayed(Duration.zero);
        sub1.close();
        disposedContainer.dispose();
        disposedReader.complete('s1');
        await Future<void>.delayed(Duration.zero);

        // Case 2: origin switches again while awaiting reader().
        final switchReader = Completer<String>();
        var readerCalls = 0;
        final fake = _ControllableResolveRepository(
          photosIds: const ['p1'],
          videosIds: const ['v1'],
        );
        final container = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(fake),
            browseShuffleRandomFactoryProvider.overrideWith((ref) => () => Random(0)),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
            browseLibraryStateReaderProvider.overrideWithValue(() {
              readerCalls += 1;
              return switchReader.future;
            }),
          ],
        );
        addTearDown(container.dispose);

        container.read(browseChromeStateProvider.notifier).selectBuiltIn(SourceReference.photos);
        final sub2 = container.listen(browseSessionProvider, (_, _) {});
        addTearDown(sub2.close);
        await _yieldUntil(() => readerCalls == 1);

        // Switch to Videos while reader() is still pending.
        container.read(browseChromeStateProvider.notifier).selectBuiltIn(SourceReference.videos);
        await Future<void>.delayed(Duration.zero);
        expect(readerCalls, 1);

        switchReader.complete('s1');
        await _yieldUntil(
          () => container.read(browseSessionProvider).asData?.value != null,
        );
        expect(
          container.read(browseSessionProvider).requireValue.session.snapshot.coalescedAssetIds,
          ['v1'],
        );
      },
    );

    test('two ProviderContainers keep libraryState and cache isolated', () async {
      var stateA = 'a1';
      var stateB = 'b1';
      final fakeA = _ControllableResolveRepository(allIds: const ['x1']);
      final fakeB = _ControllableResolveRepository(allIds: const ['y1']);

      final containerA = ProviderContainer(
        overrides: [
          assetSourceRepositoryProvider.overrideWithValue(fakeA),
          browseEmptyRetryDelaysProvider.overrideWithValue(const []),
          browseLibraryStateReaderProvider.overrideWithValue(() async => stateA),
        ],
      );
      final containerB = ProviderContainer(
        overrides: [
          assetSourceRepositoryProvider.overrideWithValue(fakeB),
          browseEmptyRetryDelaysProvider.overrideWithValue(const []),
          browseLibraryStateReaderProvider.overrideWithValue(() async => stateB),
        ],
      );
      addTearDown(containerA.dispose);
      addTearDown(containerB.dispose);

      final subA = containerA.listen(browseSessionProvider, (_, _) {});
      final subB = containerB.listen(browseSessionProvider, (_, _) {});
      addTearDown(subA.close);
      addTearDown(subB.close);

      await containerA.read(browseSessionProvider.future);
      await containerB.read(browseSessionProvider.future);
      expect(fakeA.resolveCalls, 1);
      expect(fakeB.resolveCalls, 1);

      // Only A changes state; B keeps its cache.
      stateA = 'a2';
      await containerA.read(browseSessionProvider.notifier).restartSession();
      await containerB.read(browseSessionProvider.notifier).restartSession();
      expect(fakeA.resolveCalls, 2);
      expect(fakeB.resolveCalls, 1);
    });

    test(
      'partial pool with one unavailable folder keeps partial cache under unchanged state and reloads full content after state changes on switch away and back',
      () async {
        const folderA = SourceReference(
          kind: AssetSourceKind.album,
          id: 'primary:1',
        );
        const folderB = SourceReference(
          kind: AssetSourceKind.album,
          id: 'sd:2',
        );
        final pool = SourcePoolDefinition(
          id: 'temp-two-folders',
          persistencePolicy: PersistencePolicy.ephemeral,
          orderedSourceReferences: const [folderA, folderB],
        );

        var libraryState = 'v1';
        var folderBAvailable = false;
        var poolFolderResolveCalls = 0;

        final fake = _ControllableResolveRepository(
          onResolve: (ref) async {
            if (ref == folderA) {
              poolFolderResolveCalls += 1;
              return ResolvedSource(
                sourceId: ref.id,
                assetIdentifiers: const ['f1-a', 'f1-b'],
              );
            }
            if (ref == folderB) {
              poolFolderResolveCalls += 1;
              if (!folderBAvailable) {
                throw PlatformException(code: AppError.albumUnavailable.name);
              }
              return ResolvedSource(
                sourceId: ref.id,
                assetIdentifiers: const ['f2-a'],
              );
            }
            return ResolvedSource(
              sourceId: ref.id,
              assetIdentifiers: const ['all-1'],
            );
          },
        );

        final container = ProviderContainer(
          overrides: [
            assetSourceRepositoryProvider.overrideWithValue(fake),
            browseShuffleRandomFactoryProvider.overrideWith((ref) => () => Random(0)),
            browseEmptyRetryDelaysProvider.overrideWithValue(const []),
            browseLibraryStateReaderProvider.overrideWithValue(
              () async => libraryState,
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(browseChromeStateProvider.notifier).startEphemeralPool(pool);
        final sub = container.listen(browseSessionProvider, (_, _) {});
        addTearDown(sub.close);

        // Initial load under v1: folderB throws albumUnavailable -> partial
        // snapshot ['f1-a', 'f1-b'] is loaded and cached.
        final initial = await container.read(browseSessionProvider.future);
        expect(initial.session.snapshot.coalescedAssetIds, ['f1-a', 'f1-b']);
        expect(
          container
              .read(browseSnapshotCacheProvider)[
                BrowseSnapshotCache.keyForRefs(const [folderA, folderB])
              ]
              ?.coalescedAssetIds,
          ['f1-a', 'f1-b'],
        );
        final callsAfterInitial = poolFolderResolveCalls;
        expect(callsAfterInitial, 2);

        // State stays v1: switch away to All and switch back -> reuses cached
        // partial snapshot without re-resolving pool folders.
        container.read(browseChromeStateProvider.notifier).selectBuiltIn(
          SourceReference.all,
        );
        await _yieldUntil(
          () =>
              container
                  .read(browseSessionProvider)
                  .asData
                  ?.value
                  .session
                  .snapshot
                  .coalescedAssetIds
                  .firstOrNull ==
              'all-1',
        );

        final epochBeforeReturn =
            container.read(browseSessionProvider).requireValue.roundEpoch;
        container.read(browseChromeStateProvider.notifier).resumeParkedEphemeral();
        await _yieldUntil(() {
          final value = container.read(browseSessionProvider).asData?.value;
          return value != null && value.roundEpoch > epochBeforeReturn;
        });
        expect(
          container
              .read(browseSessionProvider)
              .requireValue
              .session
              .snapshot
              .coalescedAssetIds,
          ['f1-a', 'f1-b'],
        );
        expect(poolFolderResolveCalls, callsAfterInitial);

        // State changes to v2 and folderB recovers: switch away and switch back
        // -> cache drops and pool reloads with both folders' items.
        libraryState = 'v2';
        folderBAvailable = true;

        container.read(browseChromeStateProvider.notifier).selectBuiltIn(
          SourceReference.all,
        );
        await _yieldUntil(
          () =>
              container
                  .read(browseSessionProvider)
                  .asData
                  ?.value
                  .session
                  .snapshot
                  .coalescedAssetIds
                  .firstOrNull ==
              'all-1',
        );

        final epochBeforeRecovery =
            container.read(browseSessionProvider).requireValue.roundEpoch;
        container.read(browseChromeStateProvider.notifier).resumeParkedEphemeral();
        await _yieldUntil(() {
          final value = container.read(browseSessionProvider).asData?.value;
          return value != null && value.roundEpoch > epochBeforeRecovery;
        });
        expect(
          container
              .read(browseSessionProvider)
              .requireValue
              .session
              .snapshot
              .coalescedAssetIds,
          ['f1-a', 'f1-b', 'f2-a'],
        );
        expect(poolFolderResolveCalls, callsAfterInitial + 2);
      },
    );
  });
}
