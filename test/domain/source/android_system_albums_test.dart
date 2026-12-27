import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/source/android_folder_repository.dart';
import 'package:waketok/domain/source/android_system_albums.dart';
import 'package:waketok/domain/source/smart_album_boundary.dart';
import 'package:waketok/domain/source/smart_album_catalog.dart';

AndroidFolder _folder({
  required String id,
  required String relativePath,
  String displayName = 'Folder',
  int itemCount = 1,
  required int rank,
  String? coverId,
  String volumeName = 'external_primary',
  bool onRemovableVolume = false,
}) {
  return AndroidFolder(
    folderIdentifier: id,
    volumeName: volumeName,
    onRemovableVolume: onRemovableVolume,
    displayName: displayName,
    relativePath: relativePath,
    itemCount: itemCount,
    cover: AndroidCover(
      assetIdentifier: coverId ?? 'asset_$id',
      rank: rank,
    ),
  );
}

AndroidFolderCatalog _catalog({
  List<AndroidFolder> folders = const <AndroidFolder>[],
  int photoCount = 0,
  int videoCount = 0,
  AndroidCover? newestVideo,
  int matchedVideoCount = 0,
  AndroidCover? newestMatchedVideo,
}) {
  return AndroidFolderCatalog(
    libraryState: 'state-1',
    photoCount: photoCount,
    videoCount: videoCount,
    volumeNames: const <String>['external_primary'],
    folders: folders,
    newestVideo: newestVideo,
    matchedVideoCount: matchedVideoCount,
    newestMatchedVideo: newestMatchedVideo,
  );
}

void main() {
  group('Camera folder rule', () {
    test('matches Camera and valid DCF folders ignoring case', () {
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/Camera/'), isTrue);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('dcim/camera/'), isTrue);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/CAMERA/'), isTrue);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/100MEDIA/'), isTrue);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('dcim/999_ab12/'), isTrue);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/205ABCDE/'), isTrue);
    });

    test('rejects invalid DCF numbers, lengths, characters, depth, and roots', () {
      // 099 is below 100
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/099MEDIA/'), isFalse);
      // Four-digit prefix before 5 free chars (9 chars total)
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/1000MEDIA/'), isFalse);
      // Four free characters after 3 digits
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/100MEDI/'), isFalse);
      // Six free characters after 3 digits
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/100MEDIAS/'), isFalse);
      // Hyphen inside DCF name
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/100ME-DI/'), isFalse);
      // Deeper nesting under DCIM
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/Camera/Sub/'), isFalse);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/100MEDIA/Burst/'), isFalse);
      // Not under DCIM
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('Pictures/Camera/'), isFalse);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('Movies/100MEDIA/'), isFalse);
      // Starts with DCIM but is not DCIM
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM_backup/Camera/'), isFalse);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM2/100MEDIA/'), isFalse);
      // Top-level DCIM or volume root
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder('DCIM/'), isFalse);
      expect(AndroidSmartAlbumCatalog.matchesCameraFolder(''), isFalse);
    });
  });

  group('Screenshots folder rule', () {
    test('matches singular, plural, and prefixed/suffixed leaf names', () {
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Screenshot/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('DCIM/Screenshots/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/MyScreenshotsArchive/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Download/App_screenshot_v2/'),
        isTrue,
      );
    });

    test('rejects folders where only a parent segment contains screenshot', () {
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Screenshots/Edited/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Screenshot/Clips/'),
        isFalse,
      );
      expect(AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Camera/'), isFalse);
      expect(AndroidSmartAlbumCatalog.matchesScreenshotsFolder(''), isFalse);
    });
  });

  group('Screen Recordings folder and video rules', () {
    test('matches concatenated, spaced, and underscored folder names', () {
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/ScreenRecord/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('DCIM/Screen Recordings/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/screen_record_clips/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Download/My-Screen.Recordings/'),
        isTrue,
      );
      // Only parent matches
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/ScreenRecord/Exports/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/'),
        isFalse,
      );
    });

    test('video match targets Movies/ and matches native recording file names only',
        () {
      expect(
        AndroidSmartAlbumCatalog.screenRecordingVideoMatch.relativePath,
        'Movies/',
      );

      final regex = RegExp(
        AndroidSmartAlbumCatalog.screenRecordingVideoMatch.fileNamePattern,
        caseSensitive: false,
      );

      expect(regex.hasMatch('screen-20261227-153045.mp4'), isTrue);
      expect(regex.hasMatch('SCREEN-20261227-153045.MP4'), isTrue);

      // Extra digit in date or time
      expect(regex.hasMatch('screen-202612271-153045.mp4'), isFalse);
      expect(regex.hasMatch('screen-20261227-1530456.mp4'), isFalse);
      // Fewer digits in date or time
      expect(regex.hasMatch('screen-2026122-153045.mp4'), isFalse);
      expect(regex.hasMatch('screen-20261227-15304.mp4'), isFalse);
      // Different extension or extra prefix/suffix
      expect(regex.hasMatch('screen-20261227-153045.mkv'), isFalse);
      expect(regex.hasMatch('clip-screen-20261227-153045.mp4'), isFalse);
      expect(regex.hasMatch('screen-20261227-153045.mp4.bak'), isFalse);
    });

    test('non-empty when only matched videos exist and no folder matches', () {
      final spec = AndroidSmartAlbumCatalog.byId(
        AndroidSystemAlbumIds.screenRecordings,
      )!;
      final catalog = _catalog(
        folders: <AndroidFolder>[
          _folder(
            id: 'external_primary:1',
            relativePath: 'Movies/',
            displayName: 'Movies',
            itemCount: 10,
            rank: 0,
            coverId: 'external_primary:ordinary_video',
          ),
        ],
        matchedVideoCount: 2,
        newestMatchedVideo: const AndroidCover(
          assetIdentifier: 'external_primary:recording_newest',
          rank: 3,
        ),
      );

      final match = AndroidSmartAlbumCatalog.evaluate(spec, catalog);
      expect(match.hasContent, isTrue);
      expect(match.folderIdentifiers, isEmpty);
      expect(match.itemCount, 2);
      expect(match.usesVideoMatch, isTrue);
      expect(
        match.cover,
        const AndroidCover(
          assetIdentifier: 'external_primary:recording_newest',
          rank: 3,
        ),
      );
    });
  });

  group('Cover selection across mixed folders and categories', () {
    test('picks screen recording cover even when an ordinary video in Movies/ is newer',
        () {
      final spec = AndroidSmartAlbumCatalog.byId(
        AndroidSystemAlbumIds.screenRecordings,
      )!;
      final catalog = _catalog(
        folders: <AndroidFolder>[
          _folder(
            id: 'external_primary:10',
            relativePath: 'Movies/',
            displayName: 'Movies',
            itemCount: 20,
            rank: 0,
            coverId: 'external_primary:ordinary_newest',
          ),
          _folder(
            id: 'external_primary:11',
            relativePath: 'DCIM/ScreenRecord/',
            displayName: 'ScreenRecord',
            itemCount: 4,
            rank: 5,
            coverId: 'external_primary:folder_recording',
          ),
        ],
        matchedVideoCount: 1,
        newestMatchedVideo: const AndroidCover(
          assetIdentifier: 'external_primary:movies_recording',
          rank: 2,
        ),
      );

      final match = AndroidSmartAlbumCatalog.evaluate(spec, catalog);
      expect(match.itemCount, 5);
      expect(match.folderIdentifiers, <String>['external_primary:11']);
      expect(
        match.cover,
        const AndroidCover(
          assetIdentifier: 'external_primary:movies_recording',
          rank: 2,
        ),
      );
    });

    test('picks lowest rank across multiple matched folders (internal and SD)', () {
      final spec = AndroidSmartAlbumCatalog.byId(AndroidSystemAlbumIds.camera)!;
      final catalog = _catalog(
        folders: <AndroidFolder>[
          _folder(
            id: 'external_primary:1',
            relativePath: 'DCIM/Camera/',
            displayName: 'Camera',
            itemCount: 10,
            rank: 4,
            coverId: 'external_primary:cam_old',
          ),
          _folder(
            id: 'sd_vol:2',
            volumeName: 'sd_vol',
            onRemovableVolume: true,
            relativePath: 'DCIM/100MEDIA/',
            displayName: '100MEDIA',
            itemCount: 5,
            rank: 1,
            coverId: 'sd_vol:cam_newest',
          ),
        ],
      );

      final match = AndroidSmartAlbumCatalog.evaluate(spec, catalog);
      expect(match.itemCount, 15);
      expect(
        match.folderIdentifiers,
        <String>['external_primary:1', 'sd_vol:2'],
      );
      expect(
        match.cover,
        const AndroidCover(assetIdentifier: 'sd_vol:cam_newest', rank: 1),
      );
    });
  });

  group('SmartAlbumCatalog implementations', () {
    test('Android catalog order and disabled Favourites slot', () {
      const catalog = AndroidSmartAlbumCatalog();

      expect(
        AndroidSmartAlbumCatalog.entries.map((e) => e.id).toList(),
        <String>[
          'favourites',
          'camera',
          'screenshots',
          'videos',
          'screenRecordings',
        ],
      );
      expect(androidCameraSmartAlbumSubtype, lessThan(0));
      expect(catalog.isAllowedSubtype(SmartAlbumBoundary.favorites), isFalse);
      expect(catalog.isAllowedSubtype(androidCameraSmartAlbumSubtype), isTrue);
      expect(catalog.isAllowedSubtype(211), isTrue);
      expect(catalog.isAllowedSubtype(202), isTrue);
      expect(catalog.isAllowedSubtype(220), isTrue);
      expect(catalog.isAllowedSubtype(213), isFalse); // Live Photos (iOS only)

      final unsorted = <int>[
        220,
        202,
        211,
        androidCameraSmartAlbumSubtype,
        SmartAlbumBoundary.favorites,
      ];
      expect(
        catalog.sortForDisplay(unsorted, subtypeOf: (s) => s),
        <int>[
          SmartAlbumBoundary.favorites,
          androidCameraSmartAlbumSubtype,
          211,
          202,
          220,
        ],
      );

      final favSpec = AndroidSmartAlbumCatalog.byId(
        AndroidSystemAlbumIds.favourites,
      )!;
      expect(favSpec.enabled, isFalse);
      final favMatch = AndroidSmartAlbumCatalog.evaluate(favSpec, _catalog());
      expect(favMatch.hasContent, isFalse);
    });

    test('IosSmartAlbumCatalog matches SmartAlbumBoundary across all subtypes', () {
      const catalog = IosSmartAlbumCatalog();
      final allSubtypes = <int>{
        ...SmartAlbumBoundary.whitelist,
        ...SmartAlbumBoundary.explicitExcludes,
        ...SmartAlbumBoundary.hostBruteRawValues,
        androidCameraSmartAlbumSubtype,
        -99,
        9999,
      };

      for (final subtype in allSubtypes) {
        expect(
          catalog.isAllowedSubtype(subtype),
          SmartAlbumBoundary.isWhitelisted(subtype),
          reason: 'mismatch for subtype $subtype',
        );
      }

      final sample = <int>[221, 202, 208, 203, 213, 220, 211, 201, 214, 210];
      expect(
        catalog.sortForDisplay(sample, subtypeOf: (s) => s),
        SmartAlbumBoundary.sortForDisplay(sample, subtypeOf: (s) => s),
      );
    });
  });
}
