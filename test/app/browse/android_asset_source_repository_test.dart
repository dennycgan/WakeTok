import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/android_asset_source_repository.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/source/android_folder_repository.dart';
import 'package:waketok/domain/source/android_system_albums.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';
import 'package:waketok/domain/source/asset_source_unavailable_reason.dart';
import 'package:waketok/domain/source/remembered_source_names_store.dart';
import 'package:waketok/domain/source/saved_pool_record.dart';
import 'package:waketok/domain/source/saved_pool_repository.dart';
import 'package:waketok/domain/source/source_reference.dart';

import '../../library_smoke/fake_asset_source_repository.dart';

class _FakeAndroidFolderRepository implements AndroidFolderRepository {
  AndroidFolderCatalog Function()? catalogBuilder;
  Future<AndroidFolderCatalog> Function({AndroidVideoMatch? videoMatch})?
      onListFolders;
  Future<String> Function()? onLibraryState;
  Future<List<String>> Function(
    List<String> folderIdentifiers, {
    AndroidVideoMatch? videoMatch,
  })? onResolveFolders;
  Future<Uint8List?> Function(String assetIdentifier, {required int targetSizePx})?
      onRequestCover;

  int listFoldersCalls = 0;
  int libraryStateCalls = 0;
  int resolveFoldersCalls = 0;
  int requestCoverCalls = 0;
  AndroidVideoMatch? lastListVideoMatch;
  List<String>? lastResolvedFolderIds;
  AndroidVideoMatch? lastResolvedVideoMatch;
  String? lastCoverAssetId;

  @override
  Future<AndroidFolderCatalog> listFolders({AndroidVideoMatch? videoMatch}) {
    listFoldersCalls += 1;
    lastListVideoMatch = videoMatch;
    if (onListFolders != null) {
      return onListFolders!(videoMatch: videoMatch);
    }
    return Future<AndroidFolderCatalog>.value(catalogBuilder!());
  }

  @override
  Future<String> libraryState() {
    libraryStateCalls += 1;
    if (onLibraryState != null) {
      return onLibraryState!();
    }
    return Future<String>.value(catalogBuilder!().libraryState);
  }

  @override
  Future<List<String>> resolveFolders(
    List<String> folderIdentifiers, {
    AndroidVideoMatch? videoMatch,
  }) {
    resolveFoldersCalls += 1;
    lastResolvedFolderIds = List<String>.from(folderIdentifiers);
    lastResolvedVideoMatch = videoMatch;
    if (onResolveFolders != null) {
      return onResolveFolders!(folderIdentifiers, videoMatch: videoMatch);
    }
    return Future<List<String>>.value(const <String>[]);
  }

  @override
  Future<Uint8List?> requestCover(
    String assetIdentifier, {
    required int targetSizePx,
  }) {
    requestCoverCalls += 1;
    lastCoverAssetId = assetIdentifier;
    if (onRequestCover != null) {
      return onRequestCover!(assetIdentifier, targetSizePx: targetSizePx);
    }
    return Future<Uint8List?>.value(Uint8List.fromList([1, 2, 3]));
  }
}

class _FakeRememberedSourceNamesStore implements RememberedSourceNamesStore {
  Map<String, RememberedSourceName> stored = {};
  Object? loadError;
  Object? saveError;
  int loadCalls = 0;
  int saveCalls = 0;

  @override
  Future<Map<String, RememberedSourceName>> loadAll() async {
    loadCalls += 1;
    if (loadError != null) {
      throw loadError!;
    }
    return Map<String, RememberedSourceName>.from(stored);
  }

  @override
  Future<void> saveAll(Map<String, RememberedSourceName> entries) async {
    saveCalls += 1;
    if (saveError != null) {
      throw saveError!;
    }
    stored = Map<String, RememberedSourceName>.from(entries);
  }
}

class _FakeSavedPoolRepository implements SavedPoolRepository {
  List<SavedPoolRecord> pools = const [];
  Object? loadError;

  @override
  Future<List<SavedPoolRecord>> loadAll() async {
    if (loadError != null) {
      throw loadError!;
    }
    return pools;
  }

  @override
  Future<SavedPoolRecord?> loadById(String id) async => null;

  @override
  Future<SavedPoolRecord> save({
    required String displayName,
    required List<SourceReference> orderedSourceReferences,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<SavedPoolRecord> rename({
    required String id,
    required String displayName,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> delete(String id) async {}
}

AndroidFolder _folder({
  required String id,
  required String name,
  required String relativePath,
  String volumeName = 'external_primary',
  bool onRemovableVolume = false,
  int itemCount = 3,
  String coverId = 'c1',
  int coverRank = 1,
}) {
  return AndroidFolder(
    folderIdentifier: id,
    volumeName: volumeName,
    onRemovableVolume: onRemovableVolume,
    displayName: name,
    relativePath: relativePath,
    itemCount: itemCount,
    cover: AndroidCover(assetIdentifier: coverId, rank: coverRank),
  );
}

AndroidFolderCatalog _sampleCatalog({
  String libraryState = 'v1',
  int photoCount = 10,
  int videoCount = 4,
  List<String> volumeNames = const ['external_primary', 'sd-1'],
  List<AndroidFolder>? folders,
  AndroidCover? newestVideo = const AndroidCover(assetIdentifier: 'vid-top', rank: 0),
  int matchedVideoCount = 1,
  AndroidCover? newestMatchedVideo = const AndroidCover(
    assetIdentifier: 'rec-movies',
    rank: 2,
  ),
}) {
  return AndroidFolderCatalog(
    libraryState: libraryState,
    photoCount: photoCount,
    videoCount: videoCount,
    volumeNames: volumeNames,
    folders: folders ??
        [
          _folder(
            id: 'primary:2',
            name: 'zeta',
            relativePath: 'Pictures/zeta/',
            coverId: 'cov-z',
            coverRank: 5,
          ),
          _folder(
            id: 'primary:1',
            name: 'Camera',
            relativePath: 'DCIM/Camera/',
            itemCount: 8,
            coverId: 'cov-cam',
            coverRank: 1,
          ),
          _folder(
            id: 'primary:3',
            name: 'Screenshots',
            relativePath: 'Pictures/Screenshots/',
            itemCount: 2,
            coverId: 'cov-shot',
            coverRank: 3,
          ),
          _folder(
            id: 'sd-1:9',
            name: 'Screenshots',
            relativePath: 'DCIM/Screenshots/',
            volumeName: 'sd-1',
            onRemovableVolume: true,
            itemCount: 1,
            coverId: 'cov-shot-sd',
            coverRank: 0,
          ),
        ],
    newestVideo: newestVideo,
    matchedVideoCount: matchedVideoCount,
    newestMatchedVideo: newestMatchedVideo,
  );
}

void main() {
  group('AndroidAssetSourceRepository', () {
    test(
      'built-in All / Photos / Videos resolve via builtInRepository without touching folderRepository',
      () async {
        final builtIn = FakeAssetSourceRepository(
          allIds: const ['a1', 'a2'],
          photosIds: const ['p1'],
          videosIds: const ['v1'],
        );
        final folders = _FakeAndroidFolderRepository();
        folders.onListFolders = ({videoMatch}) => throw StateError('unregistered');
        folders.onLibraryState = () => throw StateError('unregistered');
        folders.onResolveFolders = (_, {videoMatch}) =>
            throw StateError('unregistered');
        final repo = AndroidAssetSourceRepository(
          builtInRepository: builtIn,
          folderRepository: folders,
          rememberedNamesStore: _FakeRememberedSourceNamesStore(),
          savedPoolRepository: _FakeSavedPoolRepository(),
        );

        expect((await repo.resolve(SourceReference.all)).assetIdentifiers, ['a1', 'a2']);
        expect((await repo.resolve(SourceReference.photos)).assetIdentifiers, ['p1']);
        expect((await repo.resolve(SourceReference.videos)).assetIdentifiers, ['v1']);
        expect(folders.listFoldersCalls, 0);
        expect(folders.libraryStateCalls, 0);
        expect(folders.resolveFoldersCalls, 0);
      },
    );

    test(
      'listAssetSources keeps DCIM/Camera in My Albums, populates parentFolderName for 1/2/deep paths and roots, preserves parent on missing folders, and lists 3 enabled system albums',
      () async {
        final builtIn = FakeAssetSourceRepository();
        final folders = _FakeAndroidFolderRepository()
          ..catalogBuilder = () => _sampleCatalog(
            folders: [
              _folder(id: 'primary:top', name: 'Movies', relativePath: 'Movies/'),
              _folder(id: 'primary:b', name: 'beta', relativePath: 'Pictures/beta/'),
              _folder(id: 'primary:a2', name: 'Alpha', relativePath: 'Z/DeepParent/Alpha/'),
              _folder(id: 'primary:a1', name: 'alpha', relativePath: 'A/alpha/'),
              _folder(
                id: 'primary:cam',
                name: 'Camera',
                relativePath: 'DCIM/Camera/',
                coverId: 'cov-cam',
              ),
              _folder(
                id: 'primary:root',
                name: '',
                relativePath: '',
                coverId: 'cov-root',
              ),
              _folder(
                id: 'sd-1:root',
                name: '',
                relativePath: '/',
                volumeName: 'sd-1',
                onRemovableVolume: true,
                coverId: 'cov-sd-root',
              ),
            ],
            volumeNames: const ['external_primary'],
          );
        final namesStore = _FakeRememberedSourceNamesStore()
          ..stored = {
            'primary:gone': const RememberedSourceName(
              sourceId: 'primary:gone',
              displayName: 'OldTrip',
              parentFolderName: 'Pictures',
              isVolumeRoot: false,
              volumeName: 'external_primary',
              onRemovableVolume: false,
            ),
            'sd-1:ejected': const RememberedSourceName(
              sourceId: 'sd-1:ejected',
              displayName: 'CardMovies',
              parentFolderName: 'Archive',
              isVolumeRoot: false,
              volumeName: 'sd-1',
              onRemovableVolume: true,
            ),
          };
        final savedPools = _FakeSavedPoolRepository()
          ..pools = [
            SavedPoolRecord(
              id: 'sp-1',
              displayName: 'Mine',
              orderedSourceReferences: const [
                SourceReference(kind: AssetSourceKind.album, id: 'primary:gone'),
                SourceReference(kind: AssetSourceKind.album, id: 'sd-1:ejected'),
              ],
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          ];
        final repo = AndroidAssetSourceRepository(
          builtInRepository: builtIn,
          folderRepository: folders,
          rememberedNamesStore: namesStore,
          savedPoolRepository: savedPools,
        );

        final sources = await repo.listAssetSources();
        expect(
          folders.lastListVideoMatch,
          AndroidSmartAlbumCatalog.screenRecordingVideoMatch,
        );

        // Built-ins first.
        expect(sources.sublist(0, 3).map((s) => s.kind), [
          AssetSourceKind.entireLibrary,
          AssetSourceKind.mediaTypePhotos,
          AssetSourceKind.mediaTypeVideos,
        ]);
        expect(sources[0].estimatedCount, 14);
        expect(sources[1].estimatedCount, 10);
        expect(sources[2].estimatedCount, 4);

        // Live folders sorted case-insensitively by name, tie-break by path, then id.
        final live = sources.sublist(3, 10);
        expect(live.map((s) => s.id), [
          'primary:root',
          'sd-1:root',
          'primary:a1',
          'primary:a2',
          'primary:b',
          'primary:cam',
          'primary:top',
        ]);
        expect(live[0].isVolumeRoot, isTrue);
        expect(live[0].displayName, '');
        expect(live[0].parentFolderName, isNull);
        expect(live[0].onRemovableVolume, isFalse);
        expect(live[1].isVolumeRoot, isTrue);
        expect(live[1].displayName, '');
        expect(live[1].parentFolderName, isNull);
        expect(live[1].onRemovableVolume, isTrue);
        // Two-segment path -> immediate parent preserving case.
        expect(live[2].parentFolderName, 'A');
        // Three-segment path -> immediate parent only ('DeepParent', not 'Z/DeepParent').
        expect(live[3].parentFolderName, 'DeepParent');
        expect(live[4].parentFolderName, 'Pictures');
        // DCIM/Camera stays in My Albums with parent 'DCIM'.
        expect(live[5].kind, AssetSourceKind.album);
        expect(live[5].displayName, 'Camera');
        expect(live[5].parentFolderName, 'DCIM');
        // One-segment top-level folder -> parentFolderName is null.
        expect(live[6].displayName, 'Movies');
        expect(live[6].parentFolderName, isNull);
        expect(live.every((s) => !s.canAddContent), isTrue);

        // Missing remembered folders preserve parentFolderName and unavailable reasons.
        final missing = sources.sublist(10, 12);
        expect(missing.map((s) => s.id), ['sd-1:ejected', 'primary:gone']);
        expect(missing[0].parentFolderName, 'Archive');
        expect(
          missing[0].unavailableReason,
          AssetSourceUnavailableReason.storageUnavailable,
        );
        expect(missing[1].parentFolderName, 'Pictures');
        expect(
          missing[1].unavailableReason,
          AssetSourceUnavailableReason.notFound,
        );
        expect(
          missing.every((s) => s.availability == AssetSourceAvailability.unavailable),
          isTrue,
        );

        // Enabled system albums in exact order (no Favourites, no Camera).
        final smart = sources.sublist(12);
        expect(smart.map((s) => s.id), [
          AndroidSystemAlbumIds.screenshots,
          AndroidSystemAlbumIds.videos,
          AndroidSystemAlbumIds.screenRecordings,
        ]);
        expect(smart.every((s) => s.parentFolderName == null), isTrue);
        expect(smart[0].availability, AssetSourceAvailability.empty);
        expect(smart[1].availability, AssetSourceAvailability.available);
      },
    );

    test(
      'catalog cache reuses on unchanged libraryState, refreshes on change/error, coalesces concurrent calls, and smartAlbumsWithContent does not rescan',
      () async {
        final completer = Completer<AndroidFolderCatalog>();
        var currentState = 's1';
        final folders = _FakeAndroidFolderRepository()
          ..onListFolders = ({videoMatch}) {
            if (!completer.isCompleted) {
              return completer.future;
            }
            return Future<AndroidFolderCatalog>.value(
              _sampleCatalog(libraryState: currentState),
            );
          }
          ..onLibraryState = () async => currentState;
        final repo = AndroidAssetSourceRepository(
          builtInRepository: FakeAssetSourceRepository(),
          folderRepository: folders,
          rememberedNamesStore: _FakeRememberedSourceNamesStore(),
          savedPoolRepository: _FakeSavedPoolRepository(),
        );

        // Concurrent initial calls coalesce to 1 listFolders call.
        final f1 = repo.listAssetSources();
        final f2 = repo.listAssetSources();
        completer.complete(_sampleCatalog(libraryState: 's1'));
        await Future.wait([f1, f2]);
        expect(folders.listFoldersCalls, 1);
        expect(folders.libraryStateCalls, 0);

        // smartAlbumsWithContent uses cached catalog without touching Kotlin.
        final nonEmpty = await repo.smartAlbumsWithContent(const [
          AndroidSystemAlbumIds.screenshots,
          AndroidSystemAlbumIds.videos,
          AndroidSystemAlbumIds.screenRecordings,
        ]);
        expect(nonEmpty, [
          AndroidSystemAlbumIds.screenshots,
          AndroidSystemAlbumIds.videos,
          AndroidSystemAlbumIds.screenRecordings,
        ]);
        expect(folders.listFoldersCalls, 1);
        expect(folders.libraryStateCalls, 0);

        // Unchanged libraryState reuses cached catalog.
        await repo.listAssetSources();
        expect(folders.libraryStateCalls, 1);
        expect(folders.listFoldersCalls, 1);

        // Changed libraryState triggers re-list.
        currentState = 's2';
        await repo.listAssetSources();
        expect(folders.libraryStateCalls, 2);
        expect(folders.listFoldersCalls, 2);

        // libraryState failure treated as changed -> re-list.
        folders.onLibraryState = () => Future<String>.error(StateError('boom'));
        await repo.listAssetSources();
        expect(folders.libraryStateCalls, 3);
        expect(folders.listFoldersCalls, 3);
      },
    );

    test(
      'partial access (folders empty with photos/videos): lists only built-ins, preserves remembered names, and throws unauthorized on folder & system album resolve',
      () async {
        final builtIn = FakeAssetSourceRepository(videosIds: const ['v1']);
        final folders = _FakeAndroidFolderRepository();
        folders.catalogBuilder = () => _sampleCatalog(
          photoCount: 5,
          videoCount: 2,
          folders: const [],
          matchedVideoCount: 0,
          newestMatchedVideo: null,
        );
        folders.onResolveFolders = (_, {videoMatch}) async => const [];
        final namesStore = _FakeRememberedSourceNamesStore()
          ..stored = {
            'primary:1': const RememberedSourceName(
              sourceId: 'primary:1',
              displayName: 'Trips',
              isVolumeRoot: false,
              volumeName: 'external_primary',
              onRemovableVolume: false,
            ),
          };
        final repo = AndroidAssetSourceRepository(
          builtInRepository: builtIn,
          folderRepository: folders,
          rememberedNamesStore: namesStore,
          savedPoolRepository: _FakeSavedPoolRepository(),
        );

        final listed = await repo.listAssetSources();
        expect(listed.length, 3);
        expect(namesStore.saveCalls, 0);

        await expectLater(
          repo.resolve(const SourceReference(kind: AssetSourceKind.album, id: 'primary:1')),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              AppError.unauthorized.name,
            ),
          ),
        );
        await expectLater(
          repo.resolve(
            const SourceReference(
              kind: AssetSourceKind.smartAlbum,
              id: AndroidSystemAlbumIds.screenshots,
            ),
          ),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              AppError.unauthorized.name,
            ),
          ),
        );
        await expectLater(
          repo.resolve(
            const SourceReference(
              kind: AssetSourceKind.smartAlbum,
              id: AndroidSystemAlbumIds.videos,
            ),
          ),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              AppError.unauthorized.name,
            ),
          ),
        );
      },
    );

    test(
      'resolve routes album, videos smartAlbum, screenshots/screenRecordings, empty skip, and legacy camera smartAlbum as unavailable',
      () async {
        final builtIn = FakeAssetSourceRepository(videosIds: const ['v1', 'v2']);
        final folders = _FakeAndroidFolderRepository();
        folders.catalogBuilder = () => _sampleCatalog(
          folders: [
            _folder(id: 'primary:1', name: 'Screenshots', relativePath: 'Pictures/Screenshots/'),
            _folder(id: 'sd-1:9', name: 'Screenshots', relativePath: 'DCIM/Screenshots/', volumeName: 'sd-1', onRemovableVolume: true),
          ],
          matchedVideoCount: 0,
          newestMatchedVideo: null,
        );
        folders.onResolveFolders = (ids, {videoMatch}) async {
          if (ids.contains('primary:missing')) {
            return const [];
          }
          if (ids.contains('primary:err')) {
            throw PlatformException(code: 'unknown', message: 'disk error');
          }
          return ['m1', 'm2'];
        };
        final repo = AndroidAssetSourceRepository(
          builtInRepository: builtIn,
          folderRepository: folders,
          rememberedNamesStore: _FakeRememberedSourceNamesStore(),
          savedPoolRepository: _FakeSavedPoolRepository(),
        );

        // Album success.
        final albumOk = await repo.resolve(
          const SourceReference(kind: AssetSourceKind.album, id: 'primary:1'),
        );
        expect(albumOk.assetIdentifiers, ['m1', 'm2']);

        // Album empty -> albumUnavailable.
        await expectLater(
          repo.resolve(
            const SourceReference(kind: AssetSourceKind.album, id: 'primary:missing'),
          ),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              AppError.albumUnavailable.name,
            ),
          ),
        );

        // Real error propagates unchanged.
        await expectLater(
          repo.resolve(
            const SourceReference(kind: AssetSourceKind.album, id: 'primary:err'),
          ),
          throwsA(
            isA<PlatformException>().having((e) => e.code, 'code', 'unknown'),
          ),
        );

        // Smart album Videos -> delegates to builtIn videos.
        final smartVideos = await repo.resolve(
          const SourceReference(
            kind: AssetSourceKind.smartAlbum,
            id: AndroidSystemAlbumIds.videos,
          ),
        );
        expect(smartVideos.assetIdentifiers, ['v1', 'v2']);

        // Smart album Screenshots -> passes both Screenshots folders, no videoMatch.
        final smartShots = await repo.resolve(
          const SourceReference(
            kind: AssetSourceKind.smartAlbum,
            id: AndroidSystemAlbumIds.screenshots,
          ),
        );
        expect(smartShots.assetIdentifiers, ['m1', 'm2']);
        expect(folders.lastResolvedFolderIds, ['primary:1', 'sd-1:9']);
        expect(folders.lastResolvedVideoMatch, isNull);

        // Empty Screen Recordings returns empty WITHOUT calling resolveFolders.
        final callsBefore = folders.resolveFoldersCalls;
        final emptyRecs = await repo.resolve(
          const SourceReference(
            kind: AssetSourceKind.smartAlbum,
            id: AndroidSystemAlbumIds.screenRecordings,
          ),
        );
        expect(emptyRecs.assetIdentifiers, isEmpty);
        expect(folders.resolveFoldersCalls, callsBefore);

        // Legacy saved 'camera' smartAlbum -> albumUnavailable (remaining sources unaffected).
        await expectLater(
          repo.resolve(
            const SourceReference(
              kind: AssetSourceKind.smartAlbum,
              id: 'camera',
            ),
          ),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              AppError.albumUnavailable.name,
            ),
          ),
        );
      },
    );

    test(
      'Screen Recordings resolve passes screenRecordingVideoMatch when matchedVideoCount > 0',
      () async {
        final folders = _FakeAndroidFolderRepository();
        folders.catalogBuilder = () => _sampleCatalog(
          folders: [
            _folder(id: 'primary:1', name: 'Camera', relativePath: 'DCIM/Camera/'),
          ],
          matchedVideoCount: 2,
        );
        folders.onResolveFolders = (_, {videoMatch}) async => const ['vid-rec-1'];
        final repo = AndroidAssetSourceRepository(
          builtInRepository: FakeAssetSourceRepository(),
          folderRepository: folders,
          rememberedNamesStore: _FakeRememberedSourceNamesStore(),
          savedPoolRepository: _FakeSavedPoolRepository(),
        );

        final resolved = await repo.resolve(
          const SourceReference(
            kind: AssetSourceKind.smartAlbum,
            id: AndroidSystemAlbumIds.screenRecordings,
          ),
        );
        expect(resolved.assetIdentifiers, ['vid-rec-1']);
        expect(folders.lastResolvedFolderIds, isEmpty);
        expect(
          folders.lastResolvedVideoMatch,
          AndroidSmartAlbumCatalog.screenRecordingVideoMatch,
        );
      },
    );

    test(
      'covers resolve folder and system album cover asset IDs, return null for unknown and favorites',
      () async {
        final folders = _FakeAndroidFolderRepository()
          ..catalogBuilder = _sampleCatalog;
        final repo = AndroidAssetSourceRepository(
          builtInRepository: FakeAssetSourceRepository(),
          folderRepository: folders,
          rememberedNamesStore: _FakeRememberedSourceNamesStore(),
          savedPoolRepository: _FakeSavedPoolRepository(),
        );

        await repo.listAssetSources();

        expect(
          await repo.requestCoverThumbnail('primary:2', targetSizePx: 120),
          isNotNull,
        );
        expect(folders.lastCoverAssetId, 'cov-z');

        // Screenshots picks lowest rank (cov-shot-sd rank 0 < cov-shot rank 3).
        expect(
          await repo.requestCoverThumbnail(
            AndroidSystemAlbumIds.screenshots,
            targetSizePx: 120,
          ),
          isNotNull,
        );
        expect(folders.lastCoverAssetId, 'cov-shot-sd');

        // Videos uses newestVideo.
        expect(
          await repo.requestCoverThumbnail(
            AndroidSystemAlbumIds.videos,
            targetSizePx: 120,
          ),
          isNotNull,
        );
        expect(folders.lastCoverAssetId, 'vid-top');

        // Unknown returns null without calling Kotlin.
        final beforeUnknown = folders.requestCoverCalls;
        expect(
          await repo.requestCoverThumbnail('unknown', targetSizePx: 120),
          isNull,
        );
        expect(folders.requestCoverCalls, beforeUnknown);

        // Favorites returns null in Cap A4.
        expect(
          await repo.requestFavoritesSmartAlbumCoverThumbnail(targetSizePx: 120),
          isNull,
        );
      },
    );

    test(
      'remembered names: prunes unused persisted entries, retains session-seen for temp pools, skips prune on SavedPool error, skips unchanged saves, and swallows store errors',
      () async {
        var catalog = _sampleCatalog(
          libraryState: 's1',
          folders: [
            _folder(id: 'primary:keep', name: 'Keep', relativePath: 'Pictures/Keep/'),
            _folder(id: 'primary:temp', name: 'TempOnly', relativePath: 'Pictures/TempOnly/'),
          ],
          volumeNames: const ['external_primary'],
        );
        final folders = _FakeAndroidFolderRepository()
          ..catalogBuilder = () => catalog;
        final namesStore = _FakeRememberedSourceNamesStore()
          ..stored = {
            'primary:unused': const RememberedSourceName(
              sourceId: 'primary:unused',
              displayName: 'Unused',
              isVolumeRoot: false,
              volumeName: 'external_primary',
              onRemovableVolume: false,
            ),
            'primary:saved': const RememberedSourceName(
              sourceId: 'primary:saved',
              displayName: 'SavedMissing',
              isVolumeRoot: false,
              volumeName: 'external_primary',
              onRemovableVolume: false,
            ),
          };
        final savedPools = _FakeSavedPoolRepository()
          ..pools = [
            SavedPoolRecord(
              id: 'p1',
              displayName: 'Pool 1',
              orderedSourceReferences: const [
                SourceReference(kind: AssetSourceKind.album, id: 'primary:saved'),
              ],
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          ];
        final repo = AndroidAssetSourceRepository(
          builtInRepository: FakeAssetSourceRepository(),
          folderRepository: folders,
          rememberedNamesStore: namesStore,
          savedPoolRepository: savedPools,
        );

        await repo.listAssetSources();
        expect(namesStore.saveCalls, 1);
        expect(
          namesStore.stored.keys.toSet(),
          {'primary:keep', 'primary:temp', 'primary:saved'},
        );

        // Unchanged catalog does not write again.
        await repo.listAssetSources();
        expect(namesStore.saveCalls, 1);

        // primary:temp disappears -> still remembered in memory for temp pool,
        // pruned from persisted store because no Saved Pool references it.
        catalog = _sampleCatalog(
          libraryState: 's2',
          folders: [
            _folder(id: 'primary:keep', name: 'Keep', relativePath: 'Pictures/Keep/'),
          ],
          volumeNames: const ['external_primary'],
        );
        final afterDisappear = await repo.listAssetSources();
        expect(namesStore.saveCalls, 2);
        expect(namesStore.stored.keys.toSet(), {'primary:keep', 'primary:saved'});
        final tempMissing = afterDisappear.firstWhere((s) => s.id == 'primary:temp');
        expect(tempMissing.parentFolderName, 'Pictures');
        expect(tempMissing.availability, AssetSourceAvailability.unavailable);
        expect(tempMissing.unavailableReason, AssetSourceUnavailableReason.notFound);

        // SavedPoolRepository failure skips pruning (merges only).
        savedPools.loadError = StateError('db error');
        catalog = _sampleCatalog(
          libraryState: 's3',
          folders: [
            _folder(id: 'primary:keep', name: 'Keep', relativePath: 'Pictures/Keep/'),
            _folder(id: 'primary:new', name: 'New', relativePath: 'Pictures/New/'),
          ],
          volumeNames: const ['external_primary'],
        );
        await repo.listAssetSources();
        expect(
          namesStore.stored.keys.toSet(),
          {'primary:keep', 'primary:saved', 'primary:new'},
        );

        // Store save failure does not break listAssetSources.
        namesStore.saveError = StateError('disk full');
        catalog = _sampleCatalog(
          libraryState: 's4',
          folders: [
            _folder(id: 'primary:keep', name: 'Keep', relativePath: 'Pictures/Keep/'),
          ],
          volumeNames: const ['external_primary'],
        );
        final stillListed = await repo.listAssetSources();
        expect(stillListed.any((s) => s.id == 'primary:keep'), isTrue);
      },
    );

    group('shownAsSystemAlbum deduplication', () {
      test(
        'marks a single Screenshots folder true while keeping it listed and resolvable',
        () async {
          final folders = _FakeAndroidFolderRepository();
          folders.catalogBuilder = () => _sampleCatalog(
            folders: [
              _folder(
                id: 'primary:shot',
                name: 'Screenshots',
                relativePath: 'Pictures/Screenshots/',
                itemCount: 5,
              ),
              _folder(
                id: 'primary:cam',
                name: 'Camera',
                relativePath: 'DCIM/Camera/',
                itemCount: 8,
              ),
            ],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          folders.onResolveFolders = (ids, {videoMatch}) async =>
              ids.contains('primary:shot') ? const ['s1', 's2'] : const [];
          final repo = AndroidAssetSourceRepository(
            builtInRepository: FakeAssetSourceRepository(),
            folderRepository: folders,
            rememberedNamesStore: _FakeRememberedSourceNamesStore(),
            savedPoolRepository: _FakeSavedPoolRepository(),
          );

          final sources = await repo.listAssetSources();
          final shotFolder = sources.firstWhere(
            (s) => s.kind == AssetSourceKind.album && s.id == 'primary:shot',
          );
          final camFolder = sources.firstWhere(
            (s) => s.kind == AssetSourceKind.album && s.id == 'primary:cam',
          );
          final shotSmart = sources.firstWhere(
            (s) =>
                s.kind == AssetSourceKind.smartAlbum &&
                s.id == AndroidSystemAlbumIds.screenshots,
          );

          expect(shotFolder.shownAsSystemAlbum, isTrue);
          expect(shotFolder.availability, AssetSourceAvailability.available);
          expect(shotFolder.displayName, 'Screenshots');
          expect(shotFolder.parentFolderName, 'Pictures');
          expect(camFolder.shownAsSystemAlbum, isFalse);
          expect(shotSmart.availability, AssetSourceAvailability.available);

          final resolved = await repo.resolve(
            const SourceReference(
              kind: AssetSourceKind.album,
              id: 'primary:shot',
            ),
          );
          expect(resolved.assetIdentifiers, ['s1', 's2']);
        },
      );

      test(
        'hides all matched Screenshot folders across internal and SD volumes while keeping user-named archives visible',
        () async {
          var catalog = _sampleCatalog(
            libraryState: 'two-internal-and-archives',
            folders: [
              _folder(
                id: 'primary:s1',
                name: 'Screenshots',
                relativePath: 'Pictures/Screenshots/',
                itemCount: 3,
              ),
              _folder(
                id: 'primary:s2',
                name: 'Screenshots',
                relativePath: 'DCIM/Screenshots/',
                itemCount: 2,
              ),
              _folder(
                id: 'primary:old',
                name: 'Old Phone Screenshots',
                relativePath: 'Pictures/Old Phone Screenshots/',
                itemCount: 4,
              ),
              _folder(
                id: 'primary:cjk',
                name: '\u622A\u56FE Screenshots',
                relativePath: 'Pictures/\u622A\u56FE Screenshots/',
                itemCount: 2,
              ),
            ],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          final folders = _FakeAndroidFolderRepository()
            ..catalogBuilder = () => catalog;
          final repo = AndroidAssetSourceRepository(
            builtInRepository: FakeAssetSourceRepository(),
            folderRepository: folders,
            rememberedNamesStore: _FakeRememberedSourceNamesStore(),
            savedPoolRepository: _FakeSavedPoolRepository(),
          );

          final internalSources = await repo.listAssetSources();
          expect(
            internalSources.firstWhere((s) => s.id == 'primary:s1').shownAsSystemAlbum,
            isTrue,
          );
          expect(
            internalSources.firstWhere((s) => s.id == 'primary:s2').shownAsSystemAlbum,
            isTrue,
          );
          expect(
            internalSources.firstWhere((s) => s.id == 'primary:old').shownAsSystemAlbum,
            isFalse,
          );
          expect(
            internalSources.firstWhere((s) => s.id == 'primary:cjk').shownAsSystemAlbum,
            isFalse,
          );
          final internalSmart = internalSources.firstWhere(
            (s) =>
                s.kind == AssetSourceKind.smartAlbum &&
                s.id == AndroidSystemAlbumIds.screenshots,
          );
          // Only the two standard Screenshot folders (3 + 2 = 5) are included.
          expect(internalSmart.estimatedCount, 5);

          // Internal + SD card standard Screenshot folders: both are hidden and
          // combined in System Albums -> Screenshots.
          catalog = _sampleCatalog(
            libraryState: 'internal-and-sd',
            folders: [
              _folder(
                id: 'primary:s1',
                name: 'Screenshots',
                relativePath: 'Pictures/Screenshots/',
                itemCount: 3,
              ),
              _folder(
                id: 'sd-1:s2',
                name: 'Screenshots',
                relativePath: 'Pictures/Screenshots/',
                volumeName: 'sd-1',
                onRemovableVolume: true,
                itemCount: 2,
              ),
            ],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          final crossVolume = await repo.listAssetSources();
          expect(
            crossVolume.firstWhere((s) => s.id == 'primary:s1').shownAsSystemAlbum,
            isTrue,
          );
          expect(
            crossVolume.firstWhere((s) => s.id == 'sd-1:s2').shownAsSystemAlbum,
            isTrue,
          );
          final crossSmart = crossVolume.firstWhere(
            (s) =>
                s.kind == AssetSourceKind.smartAlbum &&
                s.id == AndroidSystemAlbumIds.screenshots,
          );
          expect(crossSmart.estimatedCount, 5);
        },
      );

      test(
        'hides matched Screen Recordings folder even when Movies has matched recordings while keeping Movies visible',
        () async {
          var catalog = _sampleCatalog(
            libraryState: 'rec-only',
            folders: [
              _folder(
                id: 'primary:rec',
                name: 'Screen Recordings',
                relativePath: 'Movies/Screen Recordings/',
                itemCount: 4,
              ),
            ],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          final folders = _FakeAndroidFolderRepository()
            ..catalogBuilder = () => catalog;
          final repo = AndroidAssetSourceRepository(
            builtInRepository: FakeAssetSourceRepository(),
            folderRepository: folders,
            rememberedNamesStore: _FakeRememberedSourceNamesStore(),
            savedPoolRepository: _FakeSavedPoolRepository(),
          );

          final onlyFolder = await repo.listAssetSources();
          final hiddenRec = onlyFolder.firstWhere(
            (s) => s.kind == AssetSourceKind.album && s.id == 'primary:rec',
          );
          expect(hiddenRec.shownAsSystemAlbum, isTrue);

          // When Movies/ also has matching native recordings, the Screen
          // Recordings folder stays hidden (shownAsSystemAlbum = true) while
          // Movies itself stays visible (shownAsSystemAlbum = false).
          catalog = _sampleCatalog(
            libraryState: 'rec-plus-movies',
            folders: [
              _folder(
                id: 'primary:rec',
                name: 'Screen Recordings',
                relativePath: 'Movies/Screen Recordings/',
                itemCount: 4,
              ),
              _folder(
                id: 'primary:movies',
                name: 'Movies',
                relativePath: 'Movies/',
                itemCount: 2,
              ),
            ],
            matchedVideoCount: 2,
          );
          final withMoviesMatch = await repo.listAssetSources();
          final stillHiddenRec = withMoviesMatch.firstWhere(
            (s) => s.kind == AssetSourceKind.album && s.id == 'primary:rec',
          );
          final moviesFolder = withMoviesMatch.firstWhere(
            (s) => s.kind == AssetSourceKind.album && s.id == 'primary:movies',
          );
          expect(stillHiddenRec.shownAsSystemAlbum, isTrue);
          expect(moviesFolder.shownAsSystemAlbum, isFalse);
          final recordings = withMoviesMatch.singleWhere(
            (s) => s.id == AndroidSystemAlbumIds.screenRecordings,
          );
          expect(recordings.estimatedCount, 6);
        },
      );

      test(
        'keeps a saved recording folder usable and its Download namesake separate',
        () async {
          const savedFolder = SourceReference(
            kind: AssetSourceKind.album,
            id: 'primary:rec',
          );
          final savedPools = _FakeSavedPoolRepository()
            ..pools = [
              SavedPoolRecord(
                id: 'saved',
                displayName: 'Clips',
                orderedSourceReferences: const [savedFolder],
                createdAt: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
              ),
            ];
          final folders = _FakeAndroidFolderRepository();
          folders.catalogBuilder = () => _sampleCatalog(
            photoCount: 0,
            videoCount: 2,
            folders: [
              _folder(
                id: savedFolder.id,
                name: 'ScreenRecord',
                relativePath: 'Pictures/ScreenRecord/',
                itemCount: 1,
              ),
              _folder(
                id: 'primary:download',
                name: 'ScreenRecord',
                relativePath: 'Download/ScreenRecord/',
                itemCount: 1,
              ),
            ],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          folders.onResolveFolders = (ids, {videoMatch}) async =>
              ids.single == savedFolder.id ? ['clip'] : ['download'];
          final repo = AndroidAssetSourceRepository(
            builtInRepository: FakeAssetSourceRepository(),
            folderRepository: folders,
            rememberedNamesStore: _FakeRememberedSourceNamesStore(),
            savedPoolRepository: savedPools,
          );
          final sources = await repo.listAssetSources();
          final ref = (await savedPools.loadAll()).single.orderedSourceReferences.single;
          final saved = sources.singleWhere((s) => s.id == ref.id);
          expect(saved.shownAsSystemAlbum, isTrue);
          expect(saved.availability, AssetSourceAvailability.available);
          expect(saved.displayName, 'ScreenRecord');
          expect(saved.parentFolderName, 'Pictures');
          expect((await repo.resolve(ref)).assetIdentifiers, ['clip']);
          final download = sources.singleWhere((s) => s.id == 'primary:download');
          expect(download.shownAsSystemAlbum, isFalse);
          expect(download.availability, AssetSourceAvailability.available);
          await repo.resolve(
            const SourceReference(
              kind: AssetSourceKind.smartAlbum,
              id: AndroidSystemAlbumIds.screenRecordings,
            ),
          );
          expect(folders.lastResolvedFolderIds, [savedFolder.id]);
        },
      );

      test(
        'never marks a folder true for Videos even when all videos live in one folder',
        () async {
          final folders = _FakeAndroidFolderRepository()
            ..catalogBuilder = () => _sampleCatalog(
              photoCount: 0,
              videoCount: 6,
              folders: [
                _folder(
                  id: 'primary:clips',
                  name: 'Clips',
                  relativePath: 'Movies/Clips/',
                  itemCount: 6,
                ),
              ],
              matchedVideoCount: 0,
              newestMatchedVideo: null,
            );
          final repo = AndroidAssetSourceRepository(
            builtInRepository: FakeAssetSourceRepository(),
            folderRepository: folders,
            rememberedNamesStore: _FakeRememberedSourceNamesStore(),
            savedPoolRepository: _FakeSavedPoolRepository(),
          );

          final sources = await repo.listAssetSources();
          final clips = sources.firstWhere(
            (s) => s.kind == AssetSourceKind.album && s.id == 'primary:clips',
          );
          final videosSmart = sources.firstWhere(
            (s) =>
                s.kind == AssetSourceKind.smartAlbum &&
                s.id == AndroidSystemAlbumIds.videos,
          );
          expect(clips.shownAsSystemAlbum, isFalse);
          expect(videosSmart.availability, AssetSourceAvailability.available);
        },
      );

      test(
        'keeps standard folders hidden as Screenshots changes from 1 to 2 to 1',
        () async {
          final shotA = _folder(
            id: 'primary:shot-a',
            name: 'Screenshots',
            relativePath: 'Pictures/Screenshots/',
            itemCount: 3,
          );
          final shotB = _folder(
            id: 'primary:shot-b',
            name: 'Screenshots',
            relativePath: 'DCIM/Screenshots/',
            itemCount: 1,
          );
          final otherFolders = [
            for (final (id, path) in const [
              ('primary:download', 'Download/Screenshots/'),
              ('primary:nested', 'Pictures/Trips/Screenshots/'),
              ('primary:top', 'Screenshots/'),
            ])
              _folder(id: id, name: 'Screenshots', relativePath: path),
          ];
          var catalog = _sampleCatalog(
            libraryState: 'state-1',
            folders: [shotA, ...otherFolders],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          final folders = _FakeAndroidFolderRepository()
            ..catalogBuilder = () => catalog;
          final repo = AndroidAssetSourceRepository(
            builtInRepository: FakeAssetSourceRepository(),
            folderRepository: folders,
            rememberedNamesStore: _FakeRememberedSourceNamesStore(),
            savedPoolRepository: _FakeSavedPoolRepository(),
          );

          Future<void> checkFolders(List<AndroidFolder> expected) async {
            final sources = await repo.listAssetSources();
            expect(
              sources.where((s) => s.shownAsSystemAlbum).map((s) => s.id),
              unorderedEquals(expected.map((f) => f.folderIdentifier)),
            );
            for (final folder in otherFolders) {
              final source = sources.singleWhere(
                (s) => s.id == folder.folderIdentifier,
              );
              expect(source.kind, AssetSourceKind.album);
              expect(source.availability, AssetSourceAvailability.available);
            }
            await repo.resolve(
              const SourceReference(
                kind: AssetSourceKind.smartAlbum,
                id: AndroidSystemAlbumIds.screenshots,
              ),
            );
            expect(
              folders.lastResolvedFolderIds,
              expected.map((f) => f.folderIdentifier),
            );
          }

          await checkFolders([shotA]);
          catalog = _sampleCatalog(
            libraryState: 'state-2',
            folders: [shotA, shotB, ...otherFolders],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          await checkFolders([shotA, shotB]);
          catalog = _sampleCatalog(
            libraryState: 'state-3',
            folders: [shotA, ...otherFolders],
            matchedVideoCount: 0,
            newestMatchedVideo: null,
          );
          await checkFolders([shotA]);
        },
      );
    });
  });
}
