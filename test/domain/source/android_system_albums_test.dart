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
  group('Screenshots folder rule', () {
    test('requires a direct child of Pictures or DCIM', () {
      final matches = AndroidSmartAlbumCatalog.matchesScreenshotsFolder;
      expect(matches('pictures/Screenshots'), isTrue);
      expect(matches('DcIm/Screen Shots/'), isTrue);
      for (final path in const [
        'Download/Screenshots/',
        'Movies/Screenshots/',
        'Pictures/Trips/Screenshots/',
        'Archive/DCIM/Screenshots/',
        'Screenshots/',
        'Pic_tures/Screenshots/',
      ]) {
        expect(matches(path), isFalse, reason: path);
      }
    });

    test('matches exact standard screenshot names across case and separators', () {
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Screenshot/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('DCIM/Screenshots/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/SCREENSHOTS/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Screen_Shots/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/screen-shot/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Screen.Shots/'),
        isTrue,
      );
    });

    test('rejects user-named, prefixed, suffixed, non-ASCII, and parent-only folders', () {
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Old Phone Screenshots/'),
        isFalse,
      );
      // Preserves non-ASCII characters (e.g. CJK) rather than stripping them.
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/\u622A\u56FE Screenshots/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Screenshots2/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/MyScreenshots/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/MyScreenshotsArchive/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/App_screenshot_v2/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenshotsFolder('Pictures/Screen+Shots/'),
        isFalse,
      );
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
    test('requires a direct child of Movies, DCIM or Pictures', () {
      final matches = AndroidSmartAlbumCatalog.matchesScreenRecordingFolder;
      expect(matches('movies/ScreenRecord'), isTrue);
      expect(matches('dcim/ScreenRecord/'), isTrue);
      expect(matches('PiCtUrEs/Screen Recorder/'), isTrue);
      for (final path in const [
        'Download/ScreenRecord/',
        'Movies/Trips/ScreenRecord/',
        'Archive/Pictures/ScreenRecord/',
        'ScreenRecord/',
        'Mo.vies/ScreenRecord/',
      ]) {
        expect(matches(path), isFalse, reason: path);
      }
    });

    test('matches exact standard screen recording names across case and separators', () {
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/ScreenRecord/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/Screen.Records/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/Screen_Recording/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('DCIM/Screen Recordings/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/screen-recordings/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/Screen Recorder/'),
        isTrue,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/SCREEN_RECORDERS/'),
        isTrue,
      );
      // Rejects extra words, digits, non-ASCII text, and parent-only matches.
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/screen_record_clips/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/My-Screen.Recordings/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/ScreenRecord2/'),
        isFalse,
      );
      expect(
        AndroidSmartAlbumCatalog.matchesScreenRecordingFolder('Movies/\u5F55\u5C4F Screen Recordings/'),
        isFalse,
      );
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
      final spec = AndroidSmartAlbumCatalog.byId(
        AndroidSystemAlbumIds.screenshots,
      )!;
      final catalog = _catalog(
        folders: <AndroidFolder>[
          _folder(
            id: 'external_primary:1',
            relativePath: 'Pictures/Screenshots/',
            displayName: 'Screenshots',
            itemCount: 10,
            rank: 4,
            coverId: 'external_primary:shot_old',
          ),
          _folder(
            id: 'sd_vol:2',
            volumeName: 'sd_vol',
            onRemovableVolume: true,
            relativePath: 'DCIM/Screenshots/',
            displayName: 'Screenshots',
            itemCount: 5,
            rank: 1,
            coverId: 'sd_vol:shot_newest',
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
        const AndroidCover(assetIdentifier: 'sd_vol:shot_newest', rank: 1),
      );
    });
  });

  group('SmartAlbumCatalog implementations', () {
    test('Android catalog order excludes Camera and keeps disabled Favourites slot', () {
      const catalog = AndroidSmartAlbumCatalog();

      expect(
        AndroidSmartAlbumCatalog.entries.map((e) => e.id).toList(),
        <String>[
          'favourites',
          'screenshots',
          'videos',
          'screenRecordings',
        ],
      );
      expect(AndroidSmartAlbumCatalog.byId('camera'), isNull);
      expect(catalog.isAllowedSubtype(SmartAlbumBoundary.favorites), isFalse);
      expect(catalog.isAllowedSubtype(-1), isFalse);
      expect(catalog.isAllowedSubtype(211), isTrue);
      expect(catalog.isAllowedSubtype(202), isTrue);
      expect(catalog.isAllowedSubtype(220), isTrue);
      expect(catalog.isAllowedSubtype(213), isFalse); // Live Photos (iOS only)

      final unsorted = <int>[
        220,
        202,
        211,
        SmartAlbumBoundary.favorites,
      ];
      expect(
        catalog.sortForDisplay(unsorted, subtypeOf: (s) => s),
        <int>[
          SmartAlbumBoundary.favorites,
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
        -1,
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
