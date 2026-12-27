import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/remembering_album_names_asset_source_repository.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/library/album_mutation_repository.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/library/bootstrap_waketok_album.dart';
import 'package:waketok/domain/library/waketok_album_constants.dart';
import 'package:waketok/domain/library/waketok_album_store.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_repository.dart';
import 'package:waketok/domain/source/remembered_album_names_store.dart';
import 'package:waketok/domain/source/resolved_source.dart';
import 'package:waketok/domain/source/saved_pool_record.dart';
import 'package:waketok/domain/source/saved_pool_repository.dart';
import 'package:waketok/domain/source/source_reference.dart';

import '../../domain/source/fake_saved_pool_repository.dart';

AssetSource _album(String id, String name) {
  return AssetSource(
    kind: AssetSourceKind.album,
    id: id,
    displayName: name,
    estimatedCount: 5,
    availability: AssetSourceAvailability.available,
    canAddContent: true,
  );
}

AssetSource _smartAlbum(String id, String name) {
  return AssetSource(
    kind: AssetSourceKind.smartAlbum,
    id: id,
    displayName: name,
    estimatedCount: 10,
    availability: AssetSourceAvailability.available,
    canAddContent: false,
    collectionSubtype: 203,
  );
}

AssetSource _builtInAll() {
  return const AssetSource(
    kind: AssetSourceKind.entireLibrary,
    id: 'all',
    displayName: 'All',
    estimatedCount: 20,
    availability: AssetSourceAvailability.available,
    canAddContent: false,
  );
}

class _MutableAssetSourceRepository implements AssetSourceRepository {
  _MutableAssetSourceRepository(this.sources);

  List<AssetSource> sources;

  @override
  Future<List<AssetSource>> listAssetSources() async =>
      List<AssetSource>.of(sources);

  @override
  Future<List<String>> smartAlbumsWithContent(
    List<String> albumIdentifiers,
  ) async =>
      const <String>[];

  @override
  Future<ResolvedSource> resolve(SourceReference reference) async {
    return ResolvedSource(
      sourceId: reference.id,
      assetIdentifiers: const <String>[],
    );
  }

  @override
  Future<Map<String, AssetAvailability>> getAssetAvailabilities(
    List<String> ids,
  ) async =>
      const <String, AssetAvailability>{};
}

class _RecordingAlbumNamesStore implements RememberedAlbumNamesStore {
  _RecordingAlbumNamesStore({
    Map<String, String>? initial,
    this.throwOnLoad = false,
    this.throwOnSave = false,
  }) : data = Map<String, String>.from(initial ?? const <String, String>{});

  Map<String, String> data;
  bool throwOnLoad;
  bool throwOnSave;
  int loadCalls = 0;
  int saveCalls = 0;

  @override
  Future<Map<String, String>> loadAll() async {
    loadCalls += 1;
    if (throwOnLoad) {
      throw StateError('load boom');
    }
    return Map<String, String>.from(data);
  }

  @override
  Future<void> saveAll(Map<String, String> entries) async {
    saveCalls += 1;
    if (throwOnSave) {
      throw StateError('save boom');
    }
    data = Map<String, String>.from(entries);
  }
}

class _ThrowingSavedPoolRepository implements SavedPoolRepository {
  @override
  Future<List<SavedPoolRecord>> loadAll() async {
    throw StateError('db read failed');
  }

  @override
  Future<SavedPoolRecord?> loadById(String id) => throw UnimplementedError();

  @override
  Future<SavedPoolRecord> save({
    required String displayName,
    required List<SourceReference> orderedSourceReferences,
  }) =>
      throw UnimplementedError();

  @override
  Future<SavedPoolRecord> rename({
    required String id,
    required String displayName,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> delete(String id) => throw UnimplementedError();
}

class _MemoryWakeTokAlbumStore implements WakeTokAlbumStore {
  _MemoryWakeTokAlbumStore(this._id);

  String? _id;

  @override
  Future<String?> loadAlbumId() async => _id;

  @override
  Future<void> saveAlbumId(String albumIdentifier) async {
    _id = albumIdentifier;
  }

  @override
  Future<void> clearAlbumId() async {
    _id = null;
  }
}

class _FakeAlbumMutationRepository implements AlbumMutationRepository {
  int createCalls = 0;
  String nextCreatedId = 'wt-new';

  @override
  Future<String> createAlbum(String name) async {
    createCalls += 1;
    return nextCreatedId;
  }

  @override
  Future<bool> albumContainsAsset(
    String albumIdentifier,
    String assetIdentifier,
  ) async =>
      false;

  @override
  Future<void> addAssetToAlbum(
    String assetIdentifier,
    String albumIdentifier,
  ) async {}
}

void main() {
  group('RememberingAlbumNamesAssetSourceRepository', () {
    test('records only user albums, skips smart/built-in, and skips redundant saves', () async {
      final inner = _MutableAssetSourceRepository([
        _builtInAll(),
        _smartAlbum('smart:favorites', 'Favorites'),
        _album('alb-1', 'Trips'),
        _album('alb-empty', ''),
      ]);
      final store = _RecordingAlbumNamesStore();
      final savedPools = FakeSavedPoolRepository();
      final repo = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: savedPools,
      );

      final first = await repo.listAssetSources();
      expect(
        first.map((s) => s.id),
        ['all', 'smart:favorites', 'alb-1', 'alb-empty'],
      );
      expect(store.data, {'alb-1': 'Trips'});
      expect(repo.rememberedNames.value, {'alb-1': 'Trips'});
      expect(store.saveCalls, 1);

      // Unchanged catalog does not write again.
      await repo.listAssetSources();
      expect(store.saveCalls, 1);
    });

    test('remembers renamed-then-deleted album across restart without injecting it into listAssetSources', () async {
      final inner = _MutableAssetSourceRepository([
        _builtInAll(),
        _album('alb-1', 'Trips'),
      ]);
      final store = _RecordingAlbumNamesStore();
      final savedPools = FakeSavedPoolRepository();
      await savedPools.save(
        displayName: 'My Pool',
        orderedSourceReferences: const [
          SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
          SourceReference.photos,
        ],
      );

      final session1 = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: savedPools,
      );

      await session1.listAssetSources();
      expect(store.data, {'alb-1': 'Trips'});

      // User renames album in Photos.
      inner.sources = [_builtInAll(), _album('alb-1', 'Summer Trips')];
      await session1.listAssetSources();
      expect(store.data, {'alb-1': 'Summer Trips'});

      // User deletes album in Photos, then restarts the app.
      inner.sources = [_builtInAll()];
      final session2 = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: savedPools,
      );

      // First listAssetSources after restart loads persisted names.
      final listedAfterRestart = await session2.listAssetSources();
      expect(
        listedAfterRestart.any((s) => s.id == 'alb-1'),
        isFalse,
        reason: 'deleted album must never be added to listAssetSources',
      );
      expect(session2.rememberedNames.value, {'alb-1': 'Summer Trips'});
      expect(store.data, {'alb-1': 'Summer Trips'});
    });

    test('prunes deleted album name on next refresh after its Saved Pool is deleted', () async {
      final inner = _MutableAssetSourceRepository([
        _builtInAll(),
        _album('alb-1', 'Trips'),
        _album('alb-2', 'Keep Me'),
      ]);
      final store = _RecordingAlbumNamesStore();
      final savedPools = FakeSavedPoolRepository();
      final pool = await savedPools.save(
        displayName: 'Holiday',
        orderedSourceReferences: const [
          SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
        ],
      );

      final repo = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: savedPools,
      );

      await repo.listAssetSources();
      expect(store.data, {'alb-1': 'Trips', 'alb-2': 'Keep Me'});

      // Delete alb-1 while Saved Pool still references it -> kept.
      inner.sources = [_builtInAll(), _album('alb-2', 'Keep Me')];
      await repo.listAssetSources();
      expect(store.data, {'alb-1': 'Trips', 'alb-2': 'Keep Me'});

      // Delete Saved Pool -> next refresh prunes alb-1, keeps live alb-2.
      await savedPools.delete(pool.id);
      await repo.listAssetSources();
      expect(store.data, {'alb-2': 'Keep Me'});
      expect(repo.rememberedNames.value, {'alb-2': 'Keep Me'});
    });

    test('preserves Saved Pool album names under Limited access when live list has no albums', () async {
      final inner = _MutableAssetSourceRepository([_builtInAll()]);
      final store = _RecordingAlbumNamesStore(
        initial: const {'alb-1': 'Trips', 'alb-unused': 'Old'},
      );
      final savedPools = FakeSavedPoolRepository();
      await savedPools.save(
        displayName: 'Saved',
        orderedSourceReferences: const [
          SourceReference(kind: AssetSourceKind.album, id: 'alb-1'),
        ],
      );

      final repo = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: savedPools,
      );

      final listed = await repo.listAssetSources();
      expect(listed.where((s) => s.kind == AssetSourceKind.album), isEmpty);
      expect(repo.rememberedNames.value, {'alb-1': 'Trips'});
      expect(store.data, {'alb-1': 'Trips'});
    });

    test('does not prune persisted names when Saved Pool repository load fails', () async {
      final inner = _MutableAssetSourceRepository([
        _builtInAll(),
        _album('alb-2', 'New Live'),
      ]);
      final store = _RecordingAlbumNamesStore(
        initial: const {'alb-1': 'Trips'},
      );
      final repo = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: _ThrowingSavedPoolRepository(),
      );

      final logs = <String>[];
      final origDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = origDebugPrint);

      final listed = await repo.listAssetSources();
      expect(listed.map((s) => s.id), ['all', 'alb-2']);
      expect(store.data, {'alb-1': 'Trips', 'alb-2': 'New Live'});
      expect(
        repo.rememberedNames.value,
        {'alb-1': 'Trips', 'alb-2': 'New Live'},
      );
      expect(logs.join('\n'), isNot(contains('Trips')));
      expect(logs.join('\n'), isNot(contains('New Live')));
    });

    test('store load/save failures never break listAssetSources and never log album names', () async {
      final inner = _MutableAssetSourceRepository([
        _builtInAll(),
        _album('alb-secret', 'Private Family Name'),
      ]);
      final store = _RecordingAlbumNamesStore(
        initial: const {'alb-old': 'Old Secret'},
        throwOnLoad: true,
        throwOnSave: true,
      );
      final savedPools = FakeSavedPoolRepository();
      final repo = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: savedPools,
      );

      final logs = <String>[];
      final origDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = origDebugPrint);

      // Load fails: listing still works, persisted store untouched, no save attempted.
      final first = await repo.listAssetSources();
      expect(first.map((s) => s.id), ['all', 'alb-secret']);
      expect(store.saveCalls, 0);
      expect(store.data, {'alb-old': 'Old Secret'});

      // Allow load, keep save failing: listing still works, no album name in logs.
      store.throwOnLoad = false;
      final second = await repo.listAssetSources();
      expect(second.map((s) => s.id), ['all', 'alb-secret']);
      expect(store.saveCalls, 1);
      expect(logs.join('\n'), isNot(contains('Private Family Name')));
      expect(logs.join('\n'), isNot(contains('Old Secret')));
    });

    test('deleted WakeTok album is absent from listAssetSources so bootstrapWakeTokAlbum recreates it', () async {
      const wtOldId = 'wt-old-id';
      final inner = _MutableAssetSourceRepository([
        _builtInAll(),
        _album(wtOldId, waketokAlbumTitle),
      ]);
      final store = _RecordingAlbumNamesStore();
      final savedPools = FakeSavedPoolRepository();
      await savedPools.save(
        displayName: 'Pool Using WakeTok',
        orderedSourceReferences: const [
          SourceReference(kind: AssetSourceKind.album, id: wtOldId),
        ],
      );
      final repo = RememberingAlbumNamesAssetSourceRepository(
        inner: inner,
        store: store,
        savedPoolRepository: savedPools,
      );

      // First seen while WakeTok album exists -> remembered.
      await repo.listAssetSources();
      expect(repo.rememberedNames.value[wtOldId], waketokAlbumTitle);

      // User deletes WakeTok album in Photos.
      inner.sources = [_builtInAll()];
      final kv = _MemoryWakeTokAlbumStore(wtOldId);
      final mutations = _FakeAlbumMutationRepository();

      final result = await bootstrapWakeTokAlbum(
        access: PhotosAccess.full,
        store: kv,
        assetSources: repo,
        albumMutations: mutations,
      );

      expect(result.source, WakeTokAlbumBootstrapSource.create);
      expect(result.albumId, 'wt-new');
      expect(mutations.createCalls, 1);
      expect(await kv.loadAlbumId(), 'wt-new');
      expect(
        (await repo.listAssetSources()).any((s) => s.id == wtOldId),
        isFalse,
      );
    });
  });
}
