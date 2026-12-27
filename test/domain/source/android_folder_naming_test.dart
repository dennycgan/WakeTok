import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/source/android_folder_naming.dart';
import 'package:waketok/domain/source/android_folder_repository.dart';

AndroidFolder _folder({
  required String id,
  required String displayName,
  required String relativePath,
  String volumeName = 'external_primary',
  bool onRemovableVolume = false,
}) {
  return AndroidFolder(
    folderIdentifier: id,
    volumeName: volumeName,
    onRemovableVolume: onRemovableVolume,
    displayName: displayName,
    relativePath: relativePath,
    itemCount: 3,
    cover: AndroidCover(assetIdentifier: 'asset_$id', rank: 0),
  );
}

void main() {
  group('disambiguateAndroidFolders', () {
    test('does not add parent path when duplicates differ by removable storage', () {
      final folders = <AndroidFolder>[
        _folder(
          id: 'external_primary:1',
          displayName: 'Trips',
          relativePath: 'Pictures/Trips/',
          onRemovableVolume: false,
        ),
        _folder(
          id: 'sd_vol:2',
          volumeName: 'sd_vol',
          displayName: 'trips',
          relativePath: 'Archive/trips/',
          onRemovableVolume: true,
        ),
      ];

      final named = disambiguateAndroidFolders(folders);
      expect(named['external_primary:1']?.parentPathLabel, isNull);
      expect(named['external_primary:1']?.onRemovableVolume, isFalse);
      expect(named['sd_vol:2']?.parentPathLabel, isNull);
      expect(named['sd_vol:2']?.onRemovableVolume, isTrue);
    });

    test('adds parent path for two duplicates on the same storage ignoring case', () {
      final folders = <AndroidFolder>[
        _folder(
          id: 'external_primary:1',
          displayName: 'Trips',
          relativePath: 'Pictures/Trips/',
        ),
        _folder(
          id: 'external_primary:2',
          displayName: 'trips',
          relativePath: 'Download/trips/',
        ),
      ];

      final named = disambiguateAndroidFolders(folders);
      expect(named['external_primary:1']?.parentPathLabel, 'Pictures');
      expect(named['external_primary:2']?.parentPathLabel, 'Download');
    });

    test('handles three duplicates with one top-level and two nested folders', () {
      final folders = <AndroidFolder>[
        _folder(
          id: 'external_primary:1',
          displayName: 'Work',
          relativePath: 'Work/',
        ),
        _folder(
          id: 'external_primary:2',
          displayName: 'Work',
          relativePath: 'Pictures/Work/',
        ),
        _folder(
          id: 'external_primary:3',
          displayName: 'Work',
          relativePath: 'Documents/2025/Work/',
        ),
      ];

      final named = disambiguateAndroidFolders(folders);
      // Top-level folder has no parent, so parentPathLabel stays null.
      expect(named['external_primary:1']?.parentPathLabel, isNull);
      expect(named['external_primary:1']?.isVolumeRoot, isFalse);
      expect(named['external_primary:2']?.parentPathLabel, 'Pictures');
      expect(named['external_primary:3']?.parentPathLabel, 'Documents/2025');
    });

    test('marks files directly in internal or SD volume root without parent path', () {
      final folders = <AndroidFolder>[
        _folder(
          id: 'external_primary:0',
          displayName: '',
          relativePath: '',
          onRemovableVolume: false,
        ),
        _folder(
          id: 'sd_vol:0',
          volumeName: 'sd_vol',
          displayName: '',
          relativePath: '/',
          onRemovableVolume: true,
        ),
        _folder(
          id: 'external_primary:10',
          displayName: 'Movies',
          relativePath: 'Movies/',
          onRemovableVolume: false,
        ),
      ];

      final named = disambiguateAndroidFolders(folders);
      expect(
        named['external_primary:0'],
        const AndroidFolderNameFields(
          folderIdentifier: 'external_primary:0',
          displayName: '',
          parentPathLabel: null,
          isVolumeRoot: true,
          onRemovableVolume: false,
        ),
      );
      expect(
        named['sd_vol:0'],
        const AndroidFolderNameFields(
          folderIdentifier: 'sd_vol:0',
          displayName: '',
          parentPathLabel: null,
          isVolumeRoot: true,
          onRemovableVolume: true,
        ),
      );
      expect(named['external_primary:10']?.isVolumeRoot, isFalse);
      expect(named['external_primary:10']?.parentPathLabel, isNull);
    });
  });
}
