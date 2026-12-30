import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/library/move_target_albums.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/domain/source/asset_source_availability.dart';
import 'package:waketok/domain/source/asset_source_kind.dart';

AssetSource _album({
  required String id,
  required String displayName,
  bool isVolumeRoot = false,
  bool unavailable = false,
  bool shownAsSystemAlbum = false,
  String? parentFolderName,
  bool onRemovableVolume = false,
  bool canAddContent = false,
}) {
  return AssetSource(
    kind: AssetSourceKind.album,
    id: id,
    displayName: displayName,
    estimatedCount: 1,
    availability: unavailable
        ? AssetSourceAvailability.unavailable
        : AssetSourceAvailability.available,
    canAddContent: canAddContent,
    isVolumeRoot: isVolumeRoot,
    shownAsSystemAlbum: shownAsSystemAlbum,
    parentFolderName: parentFolderName,
    onRemovableVolume: onRemovableVolume,
  );
}

void main() {
  test('keeps listAssetSources order and includes current when missing', () {
    final sources = [
      _album(id: 'a', displayName: 'A'),
      _album(id: 'b', displayName: 'B'),
      _album(id: 'c', displayName: 'C'),
    ];
    final filtered = filterMoveTargetAlbums(
      sources: sources,
      folderIdentifiers: const ['c', 'a'],
      currentFolderIdentifier: 'b',
    );
    expect(filtered.map((s) => s.id), ['a', 'b', 'c']);
  });

  test('drops volume roots and unavailable rows', () {
    final sources = [
      _album(id: 'root', displayName: '', isVolumeRoot: true),
      _album(id: 'gone', displayName: 'Gone', unavailable: true),
      _album(id: 'ok', displayName: 'OK'),
    ];
    final filtered = filterMoveTargetAlbums(
      sources: sources,
      folderIdentifiers: const ['root', 'gone', 'ok'],
      currentFolderIdentifier: 'root',
    );
    expect(filtered.map((s) => s.id), ['ok']);
  });

  test('keeps screenshots folder marked shownAsSystemAlbum', () {
    final sources = [
      _album(
        id: 'shots',
        displayName: 'Screenshots',
        shownAsSystemAlbum: true,
      ),
      _album(id: 'trips', displayName: 'Trips'),
    ];
    final filtered = filterMoveTargetAlbums(
      sources: sources,
      folderIdentifiers: const ['shots', 'trips'],
      currentFolderIdentifier: 'trips',
    );
    expect(filtered.map((s) => s.id), ['shots', 'trips']);
  });

  test('ignores canAddContent', () {
    final sources = [
      _album(id: 'a', displayName: 'A', canAddContent: false),
    ];
    final filtered = filterMoveTargetAlbums(
      sources: sources,
      folderIdentifiers: const ['a'],
      currentFolderIdentifier: null,
    );
    expect(filtered, hasLength(1));
  });

  test('hasMoveDestinationOtherThanCurrent', () {
    final onlyCurrent = [_album(id: 'cur', displayName: 'Cur')];
    expect(
      hasMoveDestinationOtherThanCurrent(
        albums: onlyCurrent,
        currentFolderId: 'cur',
      ),
      isFalse,
    );
    expect(
      hasMoveDestinationOtherThanCurrent(
        albums: [
          ...onlyCurrent,
          _album(id: 'other', displayName: 'Other'),
        ],
        currentFolderId: 'cur',
      ),
      isTrue,
    );
  });
}
