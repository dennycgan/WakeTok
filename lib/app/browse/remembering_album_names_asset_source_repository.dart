import 'package:flutter/foundation.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_repository.dart';
import 'package:waketok/domain/source/remembered_album_names_store.dart';
import 'package:waketok/domain/source/resolved_source.dart';
import 'package:waketok/domain/source/saved_pool_repository.dart';
import 'package:waketok/domain/source/source_reference.dart';

/// Composition-root wrapper for iOS [AssetSourceRepository] that remembers
/// user-album display names for composition-peek and Saved Pool Info display.
///
/// Remembered names are exposed only via [rememberedNames]; [listAssetSources]
/// always returns the inner repository's live list unchanged so callers such
/// as `bootstrapWakeTokAlbum`, Create, and Add to Album never see deleted
/// albums.
class RememberingAlbumNamesAssetSourceRepository
    implements AssetSourceRepository {
  RememberingAlbumNamesAssetSourceRepository({
    required AssetSourceRepository inner,
    required RememberedAlbumNamesStore store,
    required SavedPoolRepository savedPoolRepository,
  })  : _inner = inner,
        _store = store,
        _savedPoolRepository = savedPoolRepository;

  final AssetSourceRepository _inner;
  final RememberedAlbumNamesStore _store;
  final SavedPoolRepository _savedPoolRepository;

  final ValueNotifier<Map<String, String>> _rememberedNames =
      ValueNotifier<Map<String, String>>(const <String, String>{});

  bool _loadedPersisted = false;
  Map<String, String> _persisted = const <String, String>{};
  final Map<String, String> _sessionSeen = <String, String>{};
  Future<void> _syncChain = Future<void>.value();

  /// Read-only snapshot of remembered `albumId -> displayName` entries.
  ValueListenable<Map<String, String>> get rememberedNames => _rememberedNames;

  @override
  Future<List<AssetSource>> listAssetSources() async {
    final sources = await _inner.listAssetSources();
    await _syncRememberedNames(sources);
    return sources;
  }

  @override
  Future<List<String>> smartAlbumsWithContent(List<String> albumIdentifiers) {
    return _inner.smartAlbumsWithContent(albumIdentifiers);
  }

  @override
  Future<ResolvedSource> resolve(SourceReference reference) {
    return _inner.resolve(reference);
  }

  @override
  Future<Map<String, AssetAvailability>> getAssetAvailabilities(
    List<String> ids,
  ) {
    return _inner.getAssetAvailabilities(ids);
  }

  Future<void> _syncRememberedNames(List<AssetSource> sources) {
    final next = _syncChain.then((_) => _runSync(sources));
    _syncChain = next.catchError((_) {});
    return next;
  }

  Future<bool> _loadPersistedIfNeeded() async {
    if (_loadedPersisted) {
      return true;
    }
    try {
      final loaded = await _store.loadAll();
      _persisted = Map<String, String>.from(loaded);
      for (final entry in loaded.entries) {
        if (entry.key.isNotEmpty && entry.value.isNotEmpty) {
          _sessionSeen.putIfAbsent(entry.key, () => entry.value);
        }
      }
      _loadedPersisted = true;
      return true;
    } catch (error) {
      // Never block listing or log album names.
      debugPrint(
        'remembered album names load failed: ${error.runtimeType}',
      );
      return false;
    }
  }

  Future<void> _runSync(List<AssetSource> sources) async {
    final loadedPersisted = await _loadPersistedIfNeeded();

    final liveAlbums = <String, String>{};
    for (final source in sources) {
      if (source.kind == AssetSourceKind.album &&
          source.displayName.isNotEmpty) {
        liveAlbums[source.id] = source.displayName;
      }
    }
    _sessionSeen.addAll(liveAlbums);

    if (!loadedPersisted) {
      _publish(_sessionSeen);
      return;
    }

    Map<String, String> nextPersisted;
    try {
      final savedPools = await _savedPoolRepository.loadAll();
      final savedAlbumIds = <String>{
        for (final pool in savedPools)
          for (final ref in pool.orderedSourceReferences)
            if (ref.kind == AssetSourceKind.album) ref.id,
      };
      nextPersisted = <String, String>{...liveAlbums};
      for (final id in savedAlbumIds) {
        if (nextPersisted.containsKey(id)) {
          continue;
        }
        final remembered = _sessionSeen[id];
        if (remembered != null && remembered.isNotEmpty) {
          nextPersisted[id] = remembered;
        }
      }
      _sessionSeen
        ..clear()
        ..addAll(nextPersisted);
    } catch (error) {
      // Cannot read Saved Pools: keep existing persisted names without pruning.
      debugPrint(
        'saved pools load failed while updating remembered album names: '
        '${error.runtimeType}',
      );
      nextPersisted = <String, String>{..._persisted, ...liveAlbums};
    }

    _publish(nextPersisted);

    if (_mapsEqual(_persisted, nextPersisted)) {
      return;
    }

    try {
      await _store.saveAll(nextPersisted);
      _persisted = nextPersisted;
    } catch (error) {
      // Never block listing or log album names.
      debugPrint(
        'remembered album names save failed: ${error.runtimeType}',
      );
    }
  }

  void _publish(Map<String, String> next) {
    if (_mapsEqual(_rememberedNames.value, next)) {
      return;
    }
    _rememberedNames.value = Map<String, String>.unmodifiable(next);
  }
}

bool _mapsEqual(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) {
    return false;
  }
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
