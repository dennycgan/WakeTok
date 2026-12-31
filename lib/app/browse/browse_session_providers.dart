import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/browse_chrome_state.dart';
import 'package:waketok/app/browse/browse_l2_ready_session.dart';
import 'package:waketok/app/browse/browse_listen_session.dart';
import 'package:waketok/app/browse/browse_live_motion_watchdog.dart';
import 'package:waketok/app/browse/browse_order_preference.dart';
import 'package:waketok/app/browse/browse_origin_session_delta.dart';
import 'package:waketok/app/browse/browse_sticky_feed_data_source_id.dart';
import 'package:waketok/app/browse/process_soft_deleted_asset_ids.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/session/all_rank_order.dart';
import 'package:waketok/domain/session/build_session_queue.dart';
import 'package:waketok/domain/session/consumption_session.dart';
import 'package:waketok/domain/session/derive_default_session_profile.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/session/remove_asset_from_session_queue.dart';
import 'package:waketok/domain/session/repeat_policy.dart';
import 'package:waketok/domain/session/session_configuration.dart';
import 'package:waketok/domain/session/session_queue.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/persistence_policy.dart';
import 'package:waketok/domain/source/resolve_pool.dart';
import 'package:waketok/domain/source/resolved_pool_snapshot.dart';
import 'package:waketok/domain/source/saved_pool_record.dart';
import 'package:waketok/domain/source/source_pool_definition.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/source_resolve_attempt_mapping.dart';

export 'package:waketok/app/browse/browse_chrome_state.dart';
export 'package:waketok/app/browse/browse_order_preference.dart';
export 'package:waketok/app/browse/browse_origin_session_delta.dart';
export 'package:waketok/app/browse/browse_sticky_feed_data_source_id.dart';

/// Creates Shuffle entropy (ADR-023 D5).
///
/// A **factory** (not a cached [Random]) so each Session / round gets a fresh
/// instance. Tests override to `() => Random(seed)`.
typedef BrowseShuffleRandomFactory = Random Function();

final browseShuffleRandomFactoryProvider = Provider<BrowseShuffleRandomFactory>(
  (ref) => Random.new,
);

/// Cap 27 / ADR-056 D10: injectable All-rank map builder (tests override).
typedef BrowseAllRankMapFactory = Map<String, int> Function(List<String> allIds);

final browseAllRankMapFactoryProvider = Provider<BrowseAllRankMapFactory>(
  (ref) => buildAllRankMap,
);

/// Memoized ranks for the cached All Snapshot (same lifetime as that entry).
///
/// `null` when All is missing or empty. Watching [browseSnapshotCacheProvider]
/// drops ranks when All is invalidated (ADR-048 / ADR-056 D10).
final browseAllRankMapProvider = Provider<Map<String, int>?>((ref) {
  final cache = ref.watch(browseSnapshotCacheProvider);
  final snap = cache[BrowseSnapshotCache.keyFor(SourceReference.all)];
  if (snap == null || snap.coalescedAssetIds.isEmpty) {
    return null;
  }
  return ref.watch(browseAllRankMapFactoryProvider)(snap.coalescedAssetIds);
});

/// Optional reader for the platform media-library state marker (Cap A4).
///
/// `null` on iOS: no extra async work and identical microtask timing.
/// Overridden on Android in `lib/main.dart` to `AndroidFolderGateway.libraryState`.
final browseLibraryStateReaderProvider =
    Provider<Future<String> Function()?>((ref) => null);

final _browseLibraryStateCoordinatorProvider =
    Provider<_BrowseLibraryStateCoordinator>((ref) {
      final coordinator = _BrowseLibraryStateCoordinator(ref);
      ref.onDispose(coordinator.dispose);
      return coordinator;
    });

class _BrowseLibraryStateCoordinator {
  _BrowseLibraryStateCoordinator(this._ref);

  final Ref _ref;
  bool _disposed = false;
  String? _lastKnownState;
  Future<void>? _inFlight;

  void dispose() {
    _disposed = true;
  }

  Future<void> sync(Future<String> Function() reader) {
    final existing = _inFlight;
    if (existing != null) {
      return existing;
    }
    final future = _runOnce(reader);
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
  }

  Future<void> _runOnce(Future<String> Function() reader) async {
    try {
      final nextState = await reader();
      if (_disposed || !_ref.mounted) {
        return;
      }
      if (nextState != _lastKnownState) {
        _lastKnownState = nextState;
        _ref.read(browseSnapshotCacheProvider.notifier).clear();
      }
    } catch (error) {
      debugPrint('browse libraryState check failed: $error');
    }
  }
}

/// Cap 27 / ADR-056 D9: at most one in-flight All resolve (prefetch + ranks),
/// paired with the [BrowseSnapshotCache.token] captured when it started so a
/// cache clear drops stale write-backs and starts a fresh resolve.
({Object token, Future<ResolvedPoolSnapshot?> future})? _allResolveInFlight;

/// Fire-and-forget All Snapshot after Photos authorization settles.
///
/// Put only when successful non-empty (ADR-024). No prefetch-only retry
/// loop. Does not restart Session. Watch from Main Browse shell.
final browseAllPrefetchBinderProvider = Provider<void>((ref) {
  ref.listen<AsyncValue<PhotosAccess>>(
    photosAuthorizationProvider,
    (previous, next) {
      final access = next.asData?.value;
      if (access == PhotosAccess.full || access == PhotosAccess.limited) {
        final reader = ref.read(browseLibraryStateReaderProvider);
        if (reader == null) {
          unawaited(ensureBrowseAllSnapshotCached(ref));
        } else {
          unawaited(_syncAndPrefetchAll(ref, reader));
        }
      }
    },
    fireImmediately: true,
  );
});

Future<void> _syncAndPrefetchAll(
  Ref ref,
  Future<String> Function() reader,
) async {
  await ref.read(_browseLibraryStateCoordinatorProvider).sync(reader);
  if (!ref.mounted) {
    return;
  }
  await ensureBrowseAllSnapshotCached(ref);
}

/// Shared All resolve for prefetch and multi-source rank waits (ADR-056 D9).
Future<ResolvedPoolSnapshot?> ensureBrowseAllSnapshotCached(Ref ref) {
  final key = BrowseSnapshotCache.keyFor(SourceReference.all);
  final hit = ref.read(browseSnapshotCacheProvider)[key];
  if (hit != null && hit.coalescedAssetIds.isNotEmpty) {
    return Future<ResolvedPoolSnapshot?>.value(hit);
  }

  final token = ref.read(browseSnapshotCacheProvider.notifier).token;
  final inFlight = _allResolveInFlight;
  if (inFlight != null && identical(inFlight.token, token)) {
    return inFlight.future;
  }

  final future = _resolveAllOnce(ref, expectedToken: token);
  final entry = (token: token, future: future);
  _allResolveInFlight = entry;
  return future.whenComplete(() {
    if (identical(_allResolveInFlight, entry)) {
      _allResolveInFlight = null;
    }
  });
}

Future<ResolvedPoolSnapshot?> _resolveAllOnce(
  Ref ref, {
  required Object expectedToken,
}) async {
  final definition = browsePoolDefinition(SourceReference.all);
  final repo = ref.read(assetSourceRepositoryProvider);
  try {
    final snapshot = await resolvePool(
      definition: definition,
      resolveOne: (reference) => resolveOneFromRepository(repo, reference),
    );
    if (!ref.mounted) {
      return null;
    }
    if (snapshot.coalescedAssetIds.isNotEmpty) {
      ref
          .read(browseSnapshotCacheProvider.notifier)
          .putIfToken(expectedToken, SourceReference.all, snapshot);
    }
    return snapshot;
  } catch (_) {
    // Prefetch must not surface Host/test resolve failures (ADR-056 D9).
    return null;
  }
}

/// Cap 14.6 / ADR-025 D8: extra waits after a successful empty Snapshot.
///
/// Production: three delays (four resolve attempts including the first).
/// Tests override to `const []` so empty paths keep a single resolve.
final browseEmptyRetryDelaysProvider = Provider<List<Duration>>(
  (ref) => const [
    Duration(milliseconds: 500),
    Duration(milliseconds: 1000),
    Duration(milliseconds: 2000),
  ],
);

/// Cap 16.4 / ADR-029: current-item Layer 2 must not start until the item
/// has been current for this duration. Cap 17.5 production N = 300 ms
/// (was 500 ms; see docs/acceptance/cap17-17.5-notes.md). Tests override
/// to [Duration.zero] (same pattern as [browseEmptyRetryDelaysProvider]).
final browseLayer2DwellProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 300),
);

/// Cap 15.12: short dwell before Layer 2 on device-local first visit (N_local).
/// Production: 80 ms. Tests override to [Duration.zero] where timing is not
/// under test, or to a positive value for leave-before-dwell cases.
final browseLocalFirstVisitDwellProvider = Provider<Duration>(
  (ref) => const Duration(milliseconds: 80),
);

/// Cap 21 / ADR-044: Browse chrome authority (`activeOrigin` + parked).
///
/// Composition root (ADR-010 / ADR-023 D9). Session wiring watches this —
/// not a parallel feature-owned store.
final browseChromeStateProvider =
    NotifierProvider<BrowseChromeStateNotifier, BrowseChromeState>(
      BrowseChromeStateNotifier.new,
    );

/// Cap 27 / ADR-057 Decision 5: effective feed id (sticky ?? origin-derived).
///
/// Kept separate from [browseOriginSessionDeltaProvider] (Decision 3).
final browseEffectiveFeedDataSourceIdProvider = Provider<String>((ref) {
  final sticky = ref.watch(browseStickyFeedDataSourceIdProvider);
  if (sticky != null) {
    return sticky;
  }
  return ref.watch(browseChromeStateProvider).feedDataSourceId;
});

class BrowseChromeStateNotifier extends Notifier<BrowseChromeState> {
  @override
  BrowseChromeState build() {
    return const BrowseChromeState(
      activeOrigin: BrowseOriginBuiltIn(SourceReference.all),
      parkedEphemeralPool: null,
      lastRememberedBuiltIn: SourceReference.all,
      parkedCompositionLabels: null,
    );
  }

  /// ADR-057 D3+D5: real Session boundary — shared signal + clear sticky id.
  ///
  /// Call **before** writing [state] on every Origin path except Temp-peek
  /// promote ([BrowseSessionNotifier.promoteCurrentSessionToSavedPool]).
  void _noteRealSessionBoundary() {
    ref
        .read(browseOriginSessionDeltaProvider.notifier)
        .markRealSessionBoundary();
    ref.read(browseStickyFeedDataSourceIdProvider.notifier).clear();
  }

  /// Select a built-in tab. Preserves [BrowseChromeState.parkedEphemeralPool].
  void selectBuiltIn(SourceReference next) {
    // Pools is not a SourceReference — callers must not pass it.
    final current = state.activeOrigin;
    if (current is BrowseOriginBuiltIn && current.source == next) {
      return;
    }
    _noteRealSessionBoundary();
    state = BrowseChromeState(
      activeOrigin: BrowseOriginBuiltIn(next),
      parkedEphemeralPool: state.parkedEphemeralPool,
      lastRememberedBuiltIn: next,
      parkedCompositionLabels: state.parkedCompositionLabels,
    );
  }

  /// Cap 26.4b L2: under Limited, leave Saved origin for [lastRememberedBuiltIn].
  ///
  /// Album/smartAlbum resolve under Limited is unauthorized (ADR-021 D3);
  /// staying on Saved would show resolve-failed + Retry.
  void leaveSavedOriginForLimitedAccess() {
    if (state.activeOrigin is! BrowseOriginSavedPool) {
      return;
    }
    selectBuiltIn(state.lastRememberedBuiltIn);
  }

  /// Cap 21.3 D7: resume parked ephemeral as [activeOrigin] (new Session).
  ///
  /// No-op when [parkedEphemeralPool] is null or already the active ephemeral.
  /// Callers that need composition peek must detect the already-active case
  /// before calling this.
  void resumeParkedEphemeral() {
    final parked = state.parkedEphemeralPool;
    if (parked == null) {
      return;
    }
    final current = state.activeOrigin;
    if (current is BrowseOriginEphemeralPool && current.definition == parked) {
      return;
    }
    _noteRealSessionBoundary();
    state = BrowseChromeState(
      activeOrigin: BrowseOriginEphemeralPool(parked),
      parkedEphemeralPool: parked,
      lastRememberedBuiltIn: state.lastRememberedBuiltIn,
      parkedCompositionLabels: state.parkedCompositionLabels,
    );
  }

  /// Whether [activeOrigin] is the parked ephemeral Definition (chip peek path).
  bool get isParkedEphemeralActive {
    final parked = state.parkedEphemeralPool;
    final current = state.activeOrigin;
    return parked != null &&
        current is BrowseOriginEphemeralPool &&
        current.definition == parked;
  }

  /// Cap 21.4 / ADR-044 D6.1: Start Browsing — replace parked and activate.
  ///
  /// [compositionLabels] must match [definition.orderedSourceReferences]
  /// length when non-null (Cap 21.5 peek name freeze).
  void startEphemeralPool(
    SourcePoolDefinition definition, {
    List<String>? compositionLabels,
  }) {
    if (compositionLabels != null &&
        compositionLabels.length != definition.orderedSourceReferences.length) {
      throw ArgumentError.value(
        compositionLabels.length,
        'compositionLabels.length',
        'must match orderedSourceReferences '
            '(${definition.orderedSourceReferences.length})',
      );
    }
    _noteRealSessionBoundary();
    state = BrowseChromeState(
      activeOrigin: BrowseOriginEphemeralPool(definition),
      parkedEphemeralPool: definition,
      lastRememberedBuiltIn: state.lastRememberedBuiltIn,
      parkedCompositionLabels: compositionLabels == null
          ? null
          : List<String>.unmodifiable(compositionLabels),
    );
  }

  /// Cap 22 / ADR-047 D3: Build Save & browse — new Session (not promote).
  void startSavedPool(SavedPoolRecord record) {
    final definition = record.toDefinition();
    _noteRealSessionBoundary();
    state = BrowseChromeState(
      activeOrigin: BrowseOriginSavedPool(
        poolId: record.id,
        definition: definition,
      ),
      parkedEphemeralPool: null,
      lastRememberedBuiltIn: state.lastRememberedBuiltIn,
      parkedCompositionLabels: null,
    );
  }

  /// Cap 22.4 / ADR-046 D7: open from Saved menu — keep park; always new Session.
  ///
  /// No-op when [record] is already the active Saved origin (caller peeks).
  /// Must **not** call [BrowseSessionNotifier.promoteCurrentSessionToSavedPool]
  /// even when the recipe matches the current sources.
  void openSavedPool(SavedPoolRecord record) {
    final current = state.activeOrigin;
    if (current is BrowseOriginSavedPool && current.poolId == record.id) {
      return;
    }
    _noteRealSessionBoundary();
    state = BrowseChromeState(
      activeOrigin: BrowseOriginSavedPool(
        poolId: record.id,
        definition: record.toDefinition(),
      ),
      parkedEphemeralPool: state.parkedEphemeralPool,
      lastRememberedBuiltIn: state.lastRememberedBuiltIn,
      parkedCompositionLabels: state.parkedCompositionLabels,
    );
  }

  /// Chrome-only write for Temp-peek promote (ADR-057). Does **not** mark a
  /// real Session boundary or clear sticky feed id.
  void applyPromoteToSavedPool(SavedPoolRecord record) {
    final definition = record.toDefinition();
    state = BrowseChromeState(
      activeOrigin: BrowseOriginSavedPool(
        poolId: record.id,
        definition: definition,
      ),
      parkedEphemeralPool: null,
      lastRememberedBuiltIn: state.lastRememberedBuiltIn,
      parkedCompositionLabels: null,
    );
  }

  /// Refresh the active Saved recipe snapshot after Rename (same [poolId]).
  void replaceActiveSavedPool(SavedPoolRecord record) {
    final current = state.activeOrigin;
    if (current is! BrowseOriginSavedPool || current.poolId != record.id) {
      return;
    }
    // Same poolId — Origin equality unchanged; not a Session boundary.
    state = BrowseChromeState(
      activeOrigin: BrowseOriginSavedPool(
        poolId: record.id,
        definition: record.toDefinition(),
      ),
      parkedEphemeralPool: state.parkedEphemeralPool,
      lastRememberedBuiltIn: state.lastRememberedBuiltIn,
      parkedCompositionLabels: state.parkedCompositionLabels,
    );
  }

  /// Test injection: set parked without changing [activeOrigin].
  @visibleForTesting
  void debugSetParkedEphemeralPool(SourcePoolDefinition? parked) {
    state = state.copyWithParked(parked);
  }

  /// Test injection: same as [startEphemeralPool] (kept for Cap 21.3 tests).
  @visibleForTesting
  void debugActivateEphemeralPool(
    SourcePoolDefinition definition, {
    List<String>? compositionLabels,
  }) {
    startEphemeralPool(definition, compositionLabels: compositionLabels);
  }
}

/// Built-in projection for Main Browse tabs (All / Photos / Videos).
///
/// Cap 21.2: [build] derives from [browseChromeStateProvider] (owner B);
/// [select] writes chrome only. Not session authority — that is
/// [browseChromeStateProvider].activeOrigin.
final mainBrowseSelectedSourceProvider =
    NotifierProvider<MainBrowseSelectedSource, SourceReference>(
      MainBrowseSelectedSource.new,
    );

class MainBrowseSelectedSource extends Notifier<SourceReference> {
  @override
  SourceReference build() {
    return ref.watch(browseChromeStateProvider).projectedBuiltIn;
  }

  void select(SourceReference next) {
    ref.read(browseChromeStateProvider.notifier).selectBuiltIn(next);
  }
}

/// Process-lifetime successful Snapshot cache (ADR-014 D5 semantics; Cap 13.4
/// caches [ResolvedPoolSnapshot], not Host resolve order as feed order).
final browseSnapshotCacheProvider =
    NotifierProvider<BrowseSnapshotCache, Map<String, ResolvedPoolSnapshot>>(
      BrowseSnapshotCache.new,
    );

class BrowseSnapshotCache extends Notifier<Map<String, ResolvedPoolSnapshot>> {
  Object _token = Object();

  /// Opaque cache epoch rotated on every [clear].
  Object get token => _token;

  @override
  Map<String, ResolvedPoolSnapshot> build() => const {};

  /// Ordered Reference fingerprint (ADR-044 D6.2). Duplicates participate.
  static String keyForRefs(List<SourceReference> ordered) {
    if (ordered.isEmpty) {
      return '';
    }
    final buffer = StringBuffer();
    for (var i = 0; i < ordered.length; i++) {
      if (i > 0) {
        buffer.write('|');
      }
      final ref = ordered[i];
      buffer
        ..write(ref.kind.name)
        ..write(':')
        ..write(ref.id);
    }
    return buffer.toString();
  }

  /// Single-source key — compatible with Cap 13 callers / tests.
  static String keyFor(SourceReference source) => keyForRefs([source]);

  ResolvedPoolSnapshot? get(SourceReference source) => getForRefs([source]);

  ResolvedPoolSnapshot? getForRefs(List<SourceReference> ordered) =>
      state[keyForRefs(ordered)];

  void put(SourceReference source, ResolvedPoolSnapshot snapshot) {
    putForRefs([source], snapshot);
  }

  void putForRefs(
    List<SourceReference> ordered,
    ResolvedPoolSnapshot snapshot,
  ) {
    state = {...state, keyForRefs(ordered): snapshot};
  }

  void putIfToken(
    Object token,
    SourceReference source,
    ResolvedPoolSnapshot snapshot,
  ) {
    putForRefsIfToken(token, [source], snapshot);
  }

  void putForRefsIfToken(
    Object token,
    List<SourceReference> ordered,
    ResolvedPoolSnapshot snapshot,
  ) {
    if (!ref.mounted || !identical(_token, token)) {
      return;
    }
    putForRefs(ordered, snapshot);
  }

  void clear() {
    _token = Object();
    state = const {};
  }

  /// ADR-048: drop entries whose fingerprint includes [albumId] as an album
  /// ref. Exact segment match (`album:<id>`); does not clear unrelated keys.
  void invalidateEntriesContainingAlbum(String albumId) {
    if (albumId.isEmpty || state.isEmpty) {
      return;
    }
    final needle = 'album:$albumId';
    final next = <String, ResolvedPoolSnapshot>{};
    var removed = false;
    for (final entry in state.entries) {
      final keep = !entry.key.split('|').contains(needle);
      if (keep) {
        next[entry.key] = entry.value;
      } else {
        removed = true;
      }
    }
    if (removed) {
      state = next;
    }
  }
}

/// Ephemeral single-source SPD id for a Browse tab (not a Saved Pool).
String browsePoolDefinitionId(SourceReference source) =>
    'browse-${source.kind.name}-${source.id}';

SourcePoolDefinition browsePoolDefinition(SourceReference source) {
  return SourcePoolDefinition(
    id: browsePoolDefinitionId(source),
    persistencePolicy: PersistencePolicy.ephemeral,
    orderedSourceReferences: [source],
  );
}

/// Cap 40 §7: full-pool order kept beside the Videos-only screen list while
/// Listen is on (or after a Listen-enter read failure that still owns bypass).
@immutable
class BrowseListenBypass {
  const BrowseListenBypass({
    required this.fullPoolSnapshot,
    required this.orderedFullPoolIds,
    required this.orderPolicy,
  });

  final ResolvedPoolSnapshot fullPoolSnapshot;
  final List<String> orderedFullPoolIds;
  final OrderPolicy orderPolicy;
}

/// In-memory Browse feed session + round epoch (Cap 13.4).
class BrowseSessionView {
  const BrowseSessionView({
    required this.session,
    required this.roundEpoch,
  });

  final ConsumptionSession session;
  final int roundEpoch;

  /// Always the on-screen list (Videos-only while Listen filter is applied).
  List<String> get orderedAssetIds => session.queue.orderedAssetIds;
}

/// How a list reset ended (Cap 38).
///
/// [completed] includes a successfully resolved empty list. [superseded]
/// means a newer load took over and the reset published nothing.
/// Cap 40: [completedNoVideos] published the full pool after a Listen enter
/// read found photos but no videos (Listen discarded).
enum BrowseListResetOutcome {
  completed,
  completedNoVideos,
  failed,
  superseded,
}

/// Published as the Session error when a list reset fails (Cap 38).
///
/// Its type tells the failure state that Retry must run the reset again.
/// No other load produces it.
///
/// Cap 40: [enterListenIntent] / [repeatOne] let Retry re-arm Listen.
class BrowseListResetFailure implements Exception {
  const BrowseListResetFailure([
    this.cause,
    this.enterListenIntent = false,
    this.repeatOne,
  ]);

  final Object? cause;
  final bool enterListenIntent;
  final bool? repeatOne;

  @override
  String toString() =>
      'BrowseListResetFailure($cause, enterListen=$enterListenIntent)';
}

/// Cap 40: Listen-enter list reset (full pool + Videos filter).
class BrowseListenResetRequest {
  const BrowseListenResetRequest({
    required this.repeatOne,
    required this.control,
    this.onPauseTap,
  });

  final bool repeatOne;

  /// Shared with the Listen session so Settings/Create can convert mid-flight.
  final BrowseListenResetControl control;

  /// Cap 40: invoked from Cap 38 [BrowseListResetNotifier.notePauseTap] while
  /// the Listen-enter reset is active (does not replace [pausedByUser]).
  final void Function()? onPauseTap;
}

/// Mutable flags for an in-flight Listen-enter reset.
class BrowseListenResetControl {
  bool convertToNormalReset = false;
}

/// Runs synchronously right after a reset publishes its result.
///
/// [landingRoundEpoch] is null when nothing can be activated (empty list or
/// failure); otherwise it identifies the new list.
typedef BrowseListResetCommit = void Function({
  required int landingIndex,
  required int? landingRoundEpoch,
});

/// Main Browse Consumption Session: Snapshot cache + Shuffle Queue (ADR-023).
///
/// Origin changes are handled **imperatively** (ADR-057): [build] registers a
/// `listen` on [BrowseChromeState.activeOrigin] and reads
/// [browseOriginSessionDeltaProvider]. Identity-preserving promote → no-op
/// (Session [AsyncData] is left untouched — avoids `watch`-driven
/// `isReloading` / PageView teardown). Real Session boundary →
/// [restartSession]. First mount still loads once via [build] (no `watch`
/// required). [advanceToNextRound] reshuffles in-place for Endless Repeat
/// All (Cap 22.5 scheme A).
final browseSessionProvider =
    AsyncNotifierProvider<BrowseSessionNotifier, BrowseSessionView>(
      BrowseSessionNotifier.new,
    );

class BrowseSessionNotifier extends AsyncNotifier<BrowseSessionView> {
  int _roundEpoch = 0;

  /// Cap 40 §7: survives AsyncError while Listen enter / mid-Listen reset fails.
  BrowseListenBypass? _listenBypass;

  /// Cap 40: durable full-pool bypass (not cleared by a failed screen publish).
  BrowseListenBypass? get listenBypass => _listenBypass;

  /// Cap 14.6: one generation for both [build] and [restartSession] loads.
  int _loadGenValue = 0;

  int get _loadGen => _loadGenValue;

  /// Every newer load ends a pending list reset at once, instead of when the
  /// reset's own library read returns (Cap 38). Completing a completer is
  /// asynchronous, so this is safe inside [build].
  set _loadGen(int value) {
    _loadGenValue = value;
    _supersedePendingReset();
  }

  Completer<void>? _pendingResetSuperseded;

  void _supersedePendingReset() {
    final pending = _pendingResetSuperseded;
    _pendingResetSuperseded = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }
  }

  Random _random() => ref.read(browseShuffleRandomFactoryProvider)();

  bool _isCurrentLoad(int gen) => gen == _loadGen && ref.mounted;

  SourcePoolDefinition _definitionFor(BrowseChromeState chrome) {
    return chrome.activeDefinition(forBuiltIn: browsePoolDefinition);
  }

  @override
  Future<BrowseSessionView> build() async {
    // Imperative Origin dispatch (ADR-057): do **not** `watch` Origin —
    // a watch rebuild always enters AsyncLoading/isReloading and can tear
    // down PageView even when Decision 1 keeps the Session.
    ref.listen<BrowseOrigin>(
      browseChromeStateProvider.select((s) => s.activeOrigin),
      (previous, next) {
        if (previous == null || previous == next) {
          return;
        }
        // ADR-057 D3: shared signal only — no private promote heuristic.
        if (ref
            .read(browseOriginSessionDeltaProvider)
            .isIdentityPreservingPromote) {
          return;
        }
        unawaited(restartSession());
      },
    );

    final gen = ++_loadGen;
    final chrome = ref.read(browseChromeStateProvider);
    final definition = _definitionFor(chrome);
    final snapshot = await _snapshotFor(definition, gen: gen);
    if (!_isCurrentLoad(gen)) {
      return _parkStaleBuild();
    }
    final forSession = _snapshotForNewSession(snapshot);
    final configuration = _configurationFor(
      definition: definition,
      snapshot: forSession,
    );
    final ranks = await _ranksForOrder(
      definition: definition,
      order: configuration.orderPolicy,
      gen: gen,
    );
    if (!_isCurrentLoad(gen)) {
      return _parkStaleBuild();
    }
    final session = startConsumptionSession(
      snapshot: forSession,
      configuration: configuration,
      random: _random(),
      allRanks: ranks,
    );
    _roundEpoch += 1;
    return BrowseSessionView(session: session, roundEpoch: _roundEpoch);
  }

  /// Cap 27 / ADR-057 D1: sole keep-Session path (Temp peek Save this pool).
  ///
  /// Decision 5 sticky hold and Decision 3 promote mark are applied as
  /// **separate** steps (not one conflated if). Chrome write uses
  /// [BrowseChromeStateNotifier.applyPromoteToSavedPool] only. Session
  /// [state] is intentionally **not** rewritten — the Origin `listen`
  /// no-ops on the shared promote signal, so [AsyncData] stays put.
  void promoteCurrentSessionToSavedPool(SavedPoolRecord record) {
    final chrome = ref.read(browseChromeStateProvider);
    if (chrome.activeOrigin is! BrowseOriginEphemeralPool) {
      throw StateError(
        'promoteCurrentSessionToSavedPool requires active ephemeral Origin',
      );
    }
    if (state.asData?.value == null) {
      throw StateError(
        'promoteCurrentSessionToSavedPool requires a loaded Session',
      );
    }

    // Decision 5 — independent sticky hold (before Origin write).
    final sticky = ref.read(browseStickyFeedDataSourceIdProvider);
    if (sticky == null) {
      ref
          .read(browseStickyFeedDataSourceIdProvider.notifier)
          .hold(chrome.feedDataSourceId);
    }

    // Decision 3 — shared signal before Origin write.
    ref
        .read(browseOriginSessionDeltaProvider.notifier)
        .markIdentityPreservingPromote();

    ref.read(browseChromeStateProvider.notifier).applyPromoteToSavedPool(record);
  }

  /// Cap 24.4c: filter process soft-deletes for Session start only — never
  /// mutates [browseSnapshotCacheProvider].
  ResolvedPoolSnapshot _snapshotForNewSession(ResolvedPoolSnapshot snapshot) {
    return snapshotExcludingProcessSoftDeletes(
      snapshot: snapshot,
      excluded: ref.read(processSoftDeletedAssetIdsProvider),
    );
  }

  /// Cap 27.4 / ADR-055 + ADR-056 D7: confirm order preference.
  ///
  /// Compares against **effective** policy (`preference ?? shuffle`). Same
  /// value → no-op (does not write preference). Changed value → write
  /// preference, rebuild Queue from [sessionWorkingAssetIds] at index 0,
  /// bump [roundEpoch]. Does **not** call [restartSession]: keeps L2-ready
  /// session cache, live-motion watchdog skip ids, sticky feed id, and does
  /// not mark a real Origin Session boundary. Does **not** use
  /// [applySessionConfiguration] Continuity remap.
  ///
  /// Returns `true` when preference/queue were updated; `false` on no-op.
  Future<bool> applyConfirmedOrderPreference(OrderPolicy confirmed) async {
    final preference = ref.read(browseOrderPreferenceProvider);
    final effective = preference ?? OrderPolicy.shuffle;
    if (confirmed == effective) {
      return false;
    }

    ref.read(browseOrderPreferenceProvider.notifier).setPreference(confirmed);

    final current = state.asData?.value;
    if (current == null) {
      // Preference remembered for the next Session that has items (ADR-055 D5).
      return true;
    }

    final session = current.session;
    final oldConfig = session.queue.configuration;
    final newConfig = SessionConfiguration(
      orderPolicy: confirmed,
      advanceMode: oldConfig.advanceMode,
      repeatPolicy: oldConfig.repeatPolicy,
    );

    final chrome = ref.read(browseChromeStateProvider);
    final definition = _definitionFor(chrome);
    // Light path: do not bump [_loadGen] / enter AsyncLoading. Abort rebuild
    // if a real [restartSession] superseded us while ranks were loading.
    final loadGenAtStart = _loadGen;
    final ranks = await _ranksForOrder(
      definition: definition,
      order: confirmed,
      gen: loadGenAtStart,
    );
    if (!ref.mounted || _loadGen != loadGenAtStart) {
      return true;
    }
    final latest = state.asData?.value;
    if (latest == null) {
      return true;
    }

    final newQueue = buildSessionQueue(
      snapshot: latest.session.snapshot,
      configuration: newConfig,
      random: _random(),
      workingAssetIds: sessionWorkingAssetIds(latest.session),
      allRanks: ranks,
    );
    _roundEpoch += 1;
    state = AsyncData(
      BrowseSessionView(
        session: ConsumptionSession(
          snapshot: latest.session.snapshot,
          queue: newQueue,
          currentIndex: 0,
          playbackPositionMs: null,
        ),
        roundEpoch: _roundEpoch,
      ),
    );
    return true;
  }

  /// Endless round advance (ADR-056 D8): shuffle reshuffles; newest/oldest
  /// return to index 0 on the same ordered list. Bumps [roundEpoch].
  void advanceToNextRound() {
    final current = state.asData?.value;
    if (current == null) {
      return;
    }
    final session = current.session;
    final config = session.queue.configuration;
    if (config.repeatPolicy != RepeatPolicy.repeatAll) {
      return;
    }
    if (session.queue.orderedAssetIds.length <= 1) {
      return;
    }

    if (config.orderPolicy == OrderPolicy.shuffle) {
      final next = startNextShuffleRound(
        session: session,
        random: _random(),
      );
      if (identical(next, session)) {
        return;
      }
      _roundEpoch += 1;
      state = AsyncData(
        BrowseSessionView(session: next, roundEpoch: _roundEpoch),
      );
      return;
    }

    // newestFirst / oldestFirst: same list, land at 0.
    _roundEpoch += 1;
    state = AsyncData(
      BrowseSessionView(
        session: ConsumptionSession(
          snapshot: session.snapshot,
          queue: session.queue,
          currentIndex: 0,
          playbackPositionMs: null,
        ),
        roundEpoch: _roundEpoch,
      ),
    );
  }

  /// Cap 24.4 / ADR-050 D4: remove [assetId] from the in-memory Queue and
  /// return the landing feed index. Does **not** bump [roundEpoch], reshuffle,
  /// or touch [browseSnapshotCacheProvider].
  ///
  /// Returns `null` when no session data is loaded.
  int? removeAssetAndLand({
    required String assetId,
    required int feedIndex,
  }) {
    final current = state.asData?.value;
    if (current == null) {
      return null;
    }
    final result = removeAssetFromSessionQueue(
      session: current.session,
      assetId: assetId,
      feedIndex: feedIndex,
    );
    if (!result.removed) {
      return feedIndex;
    }
    // Cap 24.4c: process-lifetime exclusion for later Session starts.
    ref.read(processSoftDeletedAssetIdsProvider.notifier).add(assetId);
    state = AsyncData(
      BrowseSessionView(
        session: result.session,
        roundEpoch: current.roundEpoch,
      ),
    );
    return result.feedIndex;
  }

  /// Cap 14.4e / ADR-027 strength C: new Consumption Session on the current
  /// Origin (re-Shuffle), bumping [BrowseSessionView.roundEpoch].
  ///
  /// Prefer this over [Ref.invalidate] of [browseSessionProvider]: invalidate
  /// disposes this notifier and resets [_roundEpoch], so the feed PageView
  /// key (`…-r{epoch}`) may not change. Does **not** clear
  /// [browseSnapshotCacheProvider].
  ///
  /// After [AsyncLoading], unexpected throws become [AsyncError] (not a stuck
  /// spinner). [_loadGen] plus [Ref.mounted] guard writes across the async gap
  /// so a superseded restart cannot overwrite a newer load (Cap 14.6).
  Future<void> restartSession() async {
    // Cap 40 §8.3: discard Listen before any await so source switch and
    // access-scope restarts both stop Listen before the new list loads.
    ref
        .read(browseListenSessionProvider.notifier)
        .discardListenForSessionRestart();
    // Real Session boundary on the same Origin (ADR-027 / ADR-057 D5 clear).
    ref
        .read(browseOriginSessionDeltaProvider.notifier)
        .markRealSessionBoundary();
    ref.read(browseStickyFeedDataSourceIdProvider.notifier).clear();
    ref.read(browseL2ReadySessionProvider.notifier).clear();
    ref.read(browseLiveMotionWatchdogSkipIdsProvider.notifier).clear();
    final gen = ++_loadGen;
    final chrome = ref.read(browseChromeStateProvider);
    final definition = _definitionFor(chrome);
    state = const AsyncLoading();
    try {
      final snapshot = await _snapshotFor(definition, gen: gen);
      if (!_isCurrentLoad(gen)) {
        return;
      }
      final forSession = _snapshotForNewSession(snapshot);
      final configuration = _configurationFor(
        definition: definition,
        snapshot: forSession,
      );
      final ranks = await _ranksForOrder(
        definition: definition,
        order: configuration.orderPolicy,
        gen: gen,
      );
      if (!_isCurrentLoad(gen)) {
        return;
      }
      final session = startConsumptionSession(
        snapshot: forSession,
        configuration: configuration,
        random: _random(),
        allRanks: ranks,
      );
      if (!_isCurrentLoad(gen)) {
        return;
      }
      _roundEpoch += 1;
      state = AsyncData(
        BrowseSessionView(session: session, roundEpoch: _roundEpoch),
      );
    } catch (error, stackTrace) {
      if (!_isCurrentLoad(gen)) {
        return;
      }
      state = AsyncError(error, stackTrace);
    }
  }

  /// Cap 38: reload the current Origin and rebuild its list with the applied
  /// order, keeping the old list in [state] until the new one is ready.
  ///
  /// The load generation advances before the first await, so the caller can
  /// clear the Snapshot cache in the same synchronous section. The result is
  /// published together with [onCommit] in one synchronous section. When
  /// superseded, nothing is published and [onCommit] does not run.
  ///
  /// [landingIndex] maps a non-empty new list to the index to land on.
  ///
  /// Cap 40: pass [listen] to shuffle the full pool once, filter Videos for
  /// the screen list, and keep the full order in [_listenBypass].
  Future<BrowseListResetOutcome> resetCurrentList({
    required int Function(List<String> orderedAssetIds) landingIndex,
    required BrowseListResetCommit onCommit,
    BrowseListenResetRequest? listen,
  }) {
    final gen = ++_loadGen;
    final superseded = Completer<void>();
    _pendingResetSuperseded = superseded;
    ref.onDispose(() {
      if (!superseded.isCompleted) {
        superseded.complete();
      }
    });
    return Future.any<BrowseListResetOutcome>([
      _loadAndCommitReset(
        gen: gen,
        isCurrent: () => !superseded.isCompleted && _isCurrentLoad(gen),
        landingIndex: landingIndex,
        onCommit: onCommit,
        listen: listen,
      ),
      superseded.future.then((_) => BrowseListResetOutcome.superseded),
    ]);
  }

  Future<BrowseListResetOutcome> _loadAndCommitReset({
    required int gen,
    required bool Function() isCurrent,
    required int Function(List<String> orderedAssetIds) landingIndex,
    required BrowseListResetCommit onCommit,
    BrowseListenResetRequest? listen,
  }) async {
    late final ConsumptionSession session;
    late final int landing;
    var outcome = BrowseListResetOutcome.completed;
    var keepListenBypass = false;
    try {
      final definition = _definitionFor(ref.read(browseChromeStateProvider));
      final snapshot = await _snapshotFor(definition, gen: gen);
      if (!isCurrent()) {
        return BrowseListResetOutcome.superseded;
      }
      final forSession = _snapshotForNewSession(snapshot);
      if (forSession.coalescedAssetIds.isEmpty && _hasHardFailure(forSession)) {
        throw const BrowseListResetFailure('no source could be read');
      }

      var builtListen = false;
      if (listen != null && !listen.control.convertToNormalReset) {
        final built = await _buildListenEnterSession(
          isCurrent: isCurrent,
          definition: definition,
          poolSnapshot: forSession,
          listen: listen,
        );
        if (!isCurrent()) {
          return BrowseListResetOutcome.superseded;
        }
        if (built != null) {
          builtListen = true;
          session = built.session;
          final screenIds = built.screenIds;
          landing = screenIds.isEmpty ? 0 : landingIndex(screenIds);
          if (screenIds.isEmpty && forSession.coalescedAssetIds.isNotEmpty) {
            outcome = BrowseListResetOutcome.completedNoVideos;
          } else if (screenIds.isNotEmpty) {
            _listenBypass = built.bypass;
            keepListenBypass = true;
          }
        }
      }

      if (!builtListen) {
        final configuration = _configurationFor(
          definition: definition,
          snapshot: forSession,
        );
        final ranks = await _requiredRanksForReset(
          definition: definition,
          order: configuration.orderPolicy,
          snapshot: forSession,
        );
        if (!isCurrent()) {
          return BrowseListResetOutcome.superseded;
        }
        session = startConsumptionSession(
          snapshot: forSession,
          configuration: configuration,
          random: _random(),
          allRanks: ranks,
        );
        final ids = session.queue.orderedAssetIds;
        landing = ids.isEmpty ? 0 : landingIndex(ids);
      }
    } catch (error, stackTrace) {
      if (!isCurrent()) {
        return BrowseListResetOutcome.superseded;
      }
      _pendingResetSuperseded = null;
      _noteResetSessionBoundary();
      final converted = listen?.control.convertToNormalReset ?? false;
      if (converted) {
        _listenBypass = null;
      }
      final withIntent = listen != null && !converted;
      final failure = BrowseListResetFailure(
        error is BrowseListResetFailure ? error.cause : error,
        withIntent,
        withIntent ? listen!.repeatOne : null,
      );
      state = AsyncError(failure, stackTrace);
      onCommit(landingIndex: 0, landingRoundEpoch: null);
      return BrowseListResetOutcome.failed;
    }

    if (!keepListenBypass) {
      // Normal reset, no-videos, empty list, or convert-to-normal publish.
      _listenBypass = null;
    }
    _pendingResetSuperseded = null;
    _noteResetSessionBoundary();
    _roundEpoch += 1;
    state = AsyncData(
      BrowseSessionView(session: session, roundEpoch: _roundEpoch),
    );
    onCommit(
      landingIndex: landing,
      landingRoundEpoch: session.queue.orderedAssetIds.isEmpty
          ? null
          : _roundEpoch,
    );
    return outcome;
  }

  Future<({
    ConsumptionSession session,
    List<String> screenIds,
    BrowseListenBypass bypass,
  })?>
  _buildListenEnterSession({
    required bool Function() isCurrent,
    required SourcePoolDefinition definition,
    required ResolvedPoolSnapshot poolSnapshot,
    required BrowseListenResetRequest listen,
  }) async {
    final configuration = _configurationFor(
      definition: definition,
      snapshot: poolSnapshot,
    );
    final ranks = await _requiredRanksForReset(
      definition: definition,
      order: configuration.orderPolicy,
      snapshot: poolSnapshot,
    );
    if (!isCurrent() || listen.control.convertToNormalReset) {
      return null;
    }

    final fullQueue = buildSessionQueue(
      snapshot: poolSnapshot,
      configuration: configuration,
      random: _random(),
      allRanks: ranks,
    );
    final orderedFull = fullQueue.orderedAssetIds;
    final bypass = BrowseListenBypass(
      fullPoolSnapshot: poolSnapshot,
      orderedFullPoolIds: orderedFull,
      orderPolicy: configuration.orderPolicy,
    );

    final Set<String> videoIds;
    if (_definitionIsVideosOnly(definition)) {
      videoIds = poolSnapshot.coalescedAssetIds.toSet();
    } else {
      final videosSnap = await _resolveVideosSnapshotOnce();
      if (!isCurrent() || listen.control.convertToNormalReset) {
        return null;
      }
      if (videosSnap == null) {
        throw const BrowseListResetFailure('Videos source could not be read');
      }
      videoIds = videosSnap.coalescedAssetIds.toSet();
    }

    final screenIds = [
      for (final id in orderedFull)
        if (videoIds.contains(id)) id,
    ];

    if (screenIds.isEmpty) {
      final session = startConsumptionSession(
        snapshot: poolSnapshot,
        configuration: configuration,
        random: _random(),
        allRanks: ranks,
      );
      return (session: session, screenIds: const <String>[], bypass: bypass);
    }

    return (
      session: ConsumptionSession(
        snapshot: poolSnapshot,
        queue: SessionQueue(
          snapshotId: poolSnapshot.id,
          configuration: configuration,
          orderedAssetIds: screenIds,
        ),
        currentIndex: 0,
      ),
      screenIds: screenIds,
      bypass: bypass,
    );
  }

  bool _definitionIsVideosOnly(SourcePoolDefinition definition) {
    final refs = definition.orderedSourceReferences;
    return refs.length == 1 && refs.single == SourceReference.videos;
  }

  /// One Videos resolve without empty-list auto-retry (Cap 40 §7).
  Future<ResolvedPoolSnapshot?> _resolveVideosSnapshotOnce() async {
    try {
      final repo = ref.read(assetSourceRepositoryProvider);
      final snapshot = await resolvePool(
        definition: SourcePoolDefinition(
          id: 'listen-videos',
          persistencePolicy: PersistencePolicy.ephemeral,
          orderedSourceReferences: const [SourceReference.videos],
        ),
        resolveOne: (reference) => resolveOneFromRepository(repo, reference),
      );
      if (_hasHardFailure(snapshot) && snapshot.coalescedAssetIds.isEmpty) {
        return null;
      }
      return snapshot;
    } catch (_) {
      return null;
    }
  }

  /// Cap 40: restore the on-screen list from [_listenBypass] (exit path).
  ///
  /// Shuffle: [landingAssetId] at index 0, remaining ids reshuffled once via
  /// [buildSessionQueue]. Newest/oldest: land on [landingAssetId] in the
  /// stored full-pool order. Always bumps [roundEpoch]. Clears bypass.
  int restoreFullPoolFromBypass({required String? landingAssetId}) {
    final bypass = _listenBypass;
    if (bypass == null) {
      throw StateError('restoreFullPoolFromBypass requires listen bypass');
    }
    final derived = deriveDefaultSessionProfile(
      definition: _definitionFor(ref.read(browseChromeStateProvider)),
      snapshot: bypass.fullPoolSnapshot,
    );
    final configuration = SessionConfiguration(
      orderPolicy: bypass.orderPolicy,
      advanceMode: derived.advanceMode,
      repeatPolicy: derived.repeatPolicy,
    );

    late final List<String> ids;
    var landing = 0;
    if (landingAssetId != null &&
        bypass.orderedFullPoolIds.contains(landingAssetId) &&
        bypass.orderPolicy == OrderPolicy.shuffle) {
      final rest = [
        for (final id in bypass.orderedFullPoolIds)
          if (id != landingAssetId) id,
      ];
      final reshuffled = buildSessionQueue(
        snapshot: bypass.fullPoolSnapshot,
        configuration: configuration,
        random: _random(),
        workingAssetIds: rest,
      ).orderedAssetIds;
      ids = [landingAssetId, ...reshuffled];
      landing = 0;
    } else {
      ids = List<String>.from(bypass.orderedFullPoolIds);
      if (landingAssetId != null && ids.contains(landingAssetId)) {
        landing = ids.indexOf(landingAssetId);
      }
    }

    final session = ConsumptionSession(
      snapshot: bypass.fullPoolSnapshot,
      queue: SessionQueue(
        snapshotId: bypass.fullPoolSnapshot.id,
        configuration: configuration,
        orderedAssetIds: ids,
      ),
      currentIndex: ids.isEmpty ? 0 : landing.clamp(0, ids.length - 1),
    );
    _listenBypass = null;
    _noteResetSessionBoundary();
    _roundEpoch += 1;
    state = AsyncData(
      BrowseSessionView(session: session, roundEpoch: _roundEpoch),
    );
    return session.currentIndex;
  }

  /// Cap 40: adopt a new Swift Listen round order as the screen list.
  void adoptListenRoundOrder({
    required List<String> orderedAssetIds,
    required int landingIndex,
  }) {
    final current = state.asData?.value;
    if (current == null) {
      return;
    }
    final n = orderedAssetIds.length;
    final index = n == 0 ? 0 : landingIndex.clamp(0, n - 1);
    final session = ConsumptionSession(
      snapshot: current.session.snapshot,
      queue: SessionQueue(
        snapshotId: current.session.queue.snapshotId,
        configuration: current.session.queue.configuration,
        orderedAssetIds: orderedAssetIds,
      ),
      currentIndex: index,
    );
    _roundEpoch += 1;
    state = AsyncData(
      BrowseSessionView(session: session, roundEpoch: _roundEpoch),
    );
  }

  /// Cap 40: drop bypass when Listen is discarded without restore.
  void clearListenBypass() {
    _listenBypass = null;
  }

  /// A reset is a real Session boundary, but only once its result is known:
  /// clearing the sticky feed id earlier could change the old PageView key.
  void _noteResetSessionBoundary() {
    ref
        .read(browseOriginSessionDeltaProvider.notifier)
        .markRealSessionBoundary();
    ref.read(browseStickyFeedDataSourceIdProvider.notifier).clear();
    ref.read(browseL2ReadySessionProvider.notifier).clear();
    ref.read(browseLiveMotionWatchdogSkipIdsProvider.notifier).clear();
  }

  /// Like [_ranksForOrder], but a multi-source newest/oldest reset fails when
  /// All cannot be read instead of falling back to source order. Uses the
  /// returned Snapshot directly, so a later cache clear cannot drop ranks.
  Future<Map<String, int>?> _requiredRanksForReset({
    required SourcePoolDefinition definition,
    required OrderPolicy order,
    required ResolvedPoolSnapshot snapshot,
  }) async {
    if (order == OrderPolicy.shuffle ||
        definition.orderedSourceReferences.length <= 1 ||
        snapshot.coalescedAssetIds.isEmpty) {
      return null;
    }
    final all = await ensureBrowseAllSnapshotCached(ref);
    if (all == null || all.coalescedAssetIds.isEmpty) {
      throw const BrowseListResetFailure('All ranks are unavailable');
    }
    return ref.read(browseAllRankMapFactoryProvider)(all.coalescedAssetIds);
  }

  SessionConfiguration _configurationFor({
    required SourcePoolDefinition definition,
    required ResolvedPoolSnapshot snapshot,
  }) {
    final derived = deriveDefaultSessionProfile(
      definition: definition,
      snapshot: snapshot,
    );
    final preference = ref.read(browseOrderPreferenceProvider);
    if (preference == null) {
      return derived;
    }
    return SessionConfiguration(
      orderPolicy: preference,
      advanceMode: derived.advanceMode,
      repeatPolicy: derived.repeatPolicy,
    );
  }

  /// All-rank map for multi-source newest/oldest; null for shuffle / single
  /// source / when All is missing (Session falls back to coalesced order).
  Future<Map<String, int>?> _ranksForOrder({
    required SourcePoolDefinition definition,
    required OrderPolicy order,
    required int gen,
  }) async {
    if (order == OrderPolicy.shuffle) {
      return null;
    }
    if (definition.orderedSourceReferences.length <= 1) {
      return null;
    }
    await ensureBrowseAllSnapshotCached(ref);
    if (!_isCurrentLoad(gen)) {
      return null;
    }
    return ref.read(browseAllRankMapProvider);
  }

  /// Riverpod still applies [build]'s return if this Future completes with
  /// data/error while the build subscription is `running` — and a manual
  /// `state =` in [restartSession] does **not** flip that flag (only a
  /// watched-dependency rebuild or invalidate does). Returning a View or
  /// throwing here would overwrite the newer [restartSession] result with
  /// stale empty/error. Parking until dispose is intentional: onDispose
  /// runs after the subscription is cancelled, so the completion is ignored.
  Future<BrowseSessionView> _parkStaleBuild() {
    final done = Completer<BrowseSessionView>();
    if (!ref.mounted) {
      return done.future;
    }
    ref.onDispose(() {
      if (!done.isCompleted) {
        done.completeError(
          StateError('stale browse session build discarded'),
          StackTrace.empty,
        );
      }
    });
    return done.future;
  }

  Future<ResolvedPoolSnapshot> _snapshotFor(
    SourcePoolDefinition definition, {
    required int gen,
  }) async {
    final reader = ref.read(browseLibraryStateReaderProvider);
    if (reader != null) {
      await ref.read(_browseLibraryStateCoordinatorProvider).sync(reader);
      if (!_isCurrentLoad(gen)) {
        return ResolvedPoolSnapshot(
          id: definition.id,
          coalescedAssetIds: const [],
          sourceStatuses: const [],
          assetAvailabilityById: const {},
        );
      }
    }

    final cache = ref.read(browseSnapshotCacheProvider.notifier);
    final refs = definition.orderedSourceReferences;
    final hit = cache.getForRefs(refs);
    if (hit != null) {
      return hit;
    }

    Future<ResolvedPoolSnapshot> resolveOnce() {
      final repo = ref.read(assetSourceRepositoryProvider);
      return resolvePool(
        definition: definition,
        resolveOne: (reference) => resolveOneFromRepository(repo, reference),
      );
    }

    var token = cache.token;
    var snapshot = await resolveOnce();
    _cacheSuccessfulNonEmpty(cache, token, refs, snapshot);
    if (!_isCurrentLoad(gen) || !_shouldRetryEmpty(snapshot)) {
      return snapshot;
    }

    final delays = ref.read(browseEmptyRetryDelaysProvider);
    for (final delay in delays) {
      await Future<void>.delayed(delay);
      if (!_isCurrentLoad(gen)) {
        return snapshot;
      }
      token = cache.token;
      snapshot = await resolveOnce();
      _cacheSuccessfulNonEmpty(cache, token, refs, snapshot);
      if (!_isCurrentLoad(gen) || !_shouldRetryEmpty(snapshot)) {
        return snapshot;
      }
    }
    return snapshot;
  }

  void _cacheSuccessfulNonEmpty(
    BrowseSnapshotCache cache,
    Object token,
    List<SourceReference> orderedRefs,
    ResolvedPoolSnapshot snapshot,
  ) {
    // Cap 21.5 / ADR-024: never cache empty coalesced lists. Non-empty may
    // cache even when some sources hard-failed (partial pool still playable).
    // Do **not** gate this on [_hasHardFailure] — that predicate stays only
    // for ADR-025 D8 empty auto-retry via [_shouldRetryEmpty].
    // Do **not** gate this on [_isCurrentLoad] — a superseded load whose cache
    // [token] has not been invalidated still populates the cache.
    if (snapshot.coalescedAssetIds.isNotEmpty) {
      cache.putForRefsIfToken(token, orderedRefs, snapshot);
    }
  }

  /// True when any source mapped to unauthorized / unavailable.
  ///
  /// Used only by [_shouldRetryEmpty] (ADR-025 D8). Cap 21.5 partial-cache
  /// must not rewrite this predicate.
  bool _hasHardFailure(ResolvedPoolSnapshot snapshot) {
    return snapshot.sourceStatuses.any(
      (s) =>
          s.availability == AssetSourceAvailability.unauthorized ||
          s.availability == AssetSourceAvailability.unavailable,
    );
  }

  /// Successful empty → keep resolve-loading and retry. Hard failure and
  /// non-empty are terminal (ADR-025 D8).
  bool _shouldRetryEmpty(ResolvedPoolSnapshot snapshot) {
    return !_hasHardFailure(snapshot) && snapshot.coalescedAssetIds.isEmpty;
  }
}
