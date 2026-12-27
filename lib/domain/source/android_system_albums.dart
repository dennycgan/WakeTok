import 'package:waketok/domain/source/android_folder_repository.dart';
import 'package:waketok/domain/source/smart_album_boundary.dart';
import 'package:waketok/domain/source/smart_album_catalog.dart';

/// Negative subtype assigned exclusively to Android's Camera system album so
/// it never collides with PhotoKit `PHAssetCollectionSubtype` values.
const int androidCameraSmartAlbumSubtype = -1;

/// Persisted source identifiers for Android system albums.
///
/// Saved Pool recipes store these exact strings in the local database.
/// Do not rename them.
abstract final class AndroidSystemAlbumIds {
  /// Reserved in Cap A4 and enabled in Cap A6. Do not rename.
  static const String favourites = 'favourites';

  /// Camera folders under `DCIM/`. Do not rename.
  static const String camera = 'camera';

  /// Screenshot folders. Do not rename.
  static const String screenshots = 'screenshots';

  /// All videos in the library (distinct from built-in `mediaTypeVideos`).
  /// Do not rename.
  static const String videos = 'videos';

  /// Screen recording folders plus matching videos in `Movies/`. Do not rename.
  static const String screenRecordings = 'screenRecordings';
}

enum AndroidSystemAlbumKind {
  favourites,
  camera,
  screenshots,
  videos,
  screenRecordings,
}

/// One entry in Android's ordered System Albums definition table.
class AndroidSystemAlbumSpec {
  const AndroidSystemAlbumSpec({
    required this.id,
    required this.subtype,
    required this.kind,
    required this.enabled,
  });

  /// Stable identifier persisted in Saved Pool recipes. Do not rename.
  final String id;

  /// Shared smart-album subtype used for UI label lookup and sorting.
  final int subtype;
  final AndroidSystemAlbumKind kind;

  /// Whether this category is active in the current Android capability.
  final bool enabled;
}

/// Evaluated match for one Android system album against a folder catalog.
class AndroidSystemAlbumMatch {
  const AndroidSystemAlbumMatch({
    required this.spec,
    required this.folderIdentifiers,
    required this.itemCount,
    required this.cover,
    required this.usesVideoMatch,
  });

  final AndroidSystemAlbumSpec spec;
  final List<String> folderIdentifiers;
  final int itemCount;
  final AndroidCover? cover;

  /// True when resolving this category also passes
  /// [AndroidSmartAlbumCatalog.screenRecordingVideoMatch] to Kotlin.
  final bool usesVideoMatch;

  bool get hasContent => itemCount > 0;
}

/// Android System Albums catalog, display order, and pure folder/file rules.
class AndroidSmartAlbumCatalog implements SmartAlbumCatalog {
  const AndroidSmartAlbumCatalog();

  /// Ordered Android System Albums table.
  ///
  /// Order: Favourites (reserved for Cap A6), Camera, Screenshots, Videos,
  /// Screen Recordings.
  static const List<AndroidSystemAlbumSpec> entries = <AndroidSystemAlbumSpec>[
    AndroidSystemAlbumSpec(
      id: AndroidSystemAlbumIds.favourites,
      subtype: SmartAlbumBoundary.favorites,
      kind: AndroidSystemAlbumKind.favourites,
      enabled: false,
    ),
    AndroidSystemAlbumSpec(
      id: AndroidSystemAlbumIds.camera,
      subtype: androidCameraSmartAlbumSubtype,
      kind: AndroidSystemAlbumKind.camera,
      enabled: true,
    ),
    AndroidSystemAlbumSpec(
      id: AndroidSystemAlbumIds.screenshots,
      subtype: 211,
      kind: AndroidSystemAlbumKind.screenshots,
      enabled: true,
    ),
    AndroidSystemAlbumSpec(
      id: AndroidSystemAlbumIds.videos,
      subtype: 202,
      kind: AndroidSystemAlbumKind.videos,
      enabled: true,
    ),
    AndroidSystemAlbumSpec(
      id: AndroidSystemAlbumIds.screenRecordings,
      subtype: 220,
      kind: AndroidSystemAlbumKind.screenRecordings,
      enabled: true,
    ),
  ];

  /// Video predicate passed to Kotlin for native screen recordings stored
  /// directly in `Movies/`.
  ///
  /// Uses explicit `[0-9]` and `^...$` so Dart `RegExp(..., caseSensitive:
  /// false)` and Kotlin `Regex(..., RegexOption.IGNORE_CASE).matches(...)`
  /// agree on every input.
  static const AndroidVideoMatch screenRecordingVideoMatch = AndroidVideoMatch(
    relativePath: 'Movies/',
    fileNamePattern: r'^screen-[0-9]{8}-[0-9]{6}\.mp4$',
  );

  /// DCF directory name: 3 digits (100–999) + 5 ASCII alphanumeric/underscore
  /// characters (JEITA CP-3461).
  static final RegExp _dcfFolderPattern = RegExp(
    r'^[1-9][0-9]{2}[A-Za-z0-9_]{5}$',
  );

  static final RegExp _nonAlphanumeric = RegExp(r'[^a-z0-9]');

  static List<AndroidSystemAlbumSpec> get enabledEntries => <AndroidSystemAlbumSpec>[
        for (final entry in entries)
          if (entry.enabled) entry,
      ];

  static AndroidSystemAlbumSpec? byId(String id) {
    for (final entry in entries) {
      if (entry.id == id) {
        return entry;
      }
    }
    return null;
  }

  /// Splits a MediaStore relative path into non-empty path segments.
  static List<String> relativePathSegments(String relativePath) {
    if (relativePath.isEmpty) {
      return const <String>[];
    }
    return <String>[
      for (final segment in relativePath.split('/'))
        if (segment.isNotEmpty) segment,
    ];
  }

  /// Camera: exactly two path segments under `DCIM/` whose child folder is
  /// `Camera` (case-insensitive) or a valid DCF directory name.
  static bool matchesCameraFolder(String relativePath) {
    final segments = relativePathSegments(relativePath);
    if (segments.length != 2) {
      return false;
    }
    if (segments[0].toLowerCase() != 'dcim') {
      return false;
    }
    final leaf = segments[1];
    return leaf.toLowerCase() == 'camera' || _dcfFolderPattern.hasMatch(leaf);
  }

  /// Screenshots: last path segment contains `screenshot` (case-insensitive).
  static bool matchesScreenshotsFolder(String relativePath) {
    final segments = relativePathSegments(relativePath);
    if (segments.isEmpty) {
      return false;
    }
    return segments.last.toLowerCase().contains('screenshot');
  }

  /// Screen Recordings folder: last path segment lowercased with non-ASCII
  /// alphanumeric characters stripped contains `screenrecord`.
  static bool matchesScreenRecordingFolder(String relativePath) {
    final segments = relativePathSegments(relativePath);
    if (segments.isEmpty) {
      return false;
    }
    final compact = segments.last.toLowerCase().replaceAll(_nonAlphanumeric, '');
    return compact.contains('screenrecord');
  }

  /// Evaluates [spec] against [catalog], returning matched folder identifiers,
  /// item count, and lowest-rank cover.
  ///
  /// For [AndroidSystemAlbumKind.screenRecordings], the folder rule (leaf
  /// contains `screenrecord`) and the video-match rule (exact `Movies/`) are
  /// disjoint, so adding `catalog.matchedVideoCount` never double-counts.
  static AndroidSystemAlbumMatch evaluate(
    AndroidSystemAlbumSpec spec,
    AndroidFolderCatalog catalog,
  ) {
    if (!spec.enabled) {
      return AndroidSystemAlbumMatch(
        spec: spec,
        folderIdentifiers: const <String>[],
        itemCount: 0,
        cover: null,
        usesVideoMatch: false,
      );
    }

    switch (spec.kind) {
      case AndroidSystemAlbumKind.favourites:
        return AndroidSystemAlbumMatch(
          spec: spec,
          folderIdentifiers: const <String>[],
          itemCount: 0,
          cover: null,
          usesVideoMatch: false,
        );
      case AndroidSystemAlbumKind.camera:
        return _evaluateFolderCategory(
          spec,
          catalog.folders,
          matchesCameraFolder,
        );
      case AndroidSystemAlbumKind.screenshots:
        return _evaluateFolderCategory(
          spec,
          catalog.folders,
          matchesScreenshotsFolder,
        );
      case AndroidSystemAlbumKind.videos:
        return AndroidSystemAlbumMatch(
          spec: spec,
          folderIdentifiers: const <String>[],
          itemCount: catalog.videoCount,
          cover: catalog.newestVideo,
          usesVideoMatch: false,
        );
      case AndroidSystemAlbumKind.screenRecordings:
        return _evaluateScreenRecordings(spec, catalog);
    }
  }

  static AndroidSystemAlbumMatch _evaluateFolderCategory(
    AndroidSystemAlbumSpec spec,
    List<AndroidFolder> folders,
    bool Function(String relativePath) matcher,
  ) {
    final ids = <String>[];
    var count = 0;
    AndroidCover? bestCover;
    for (final folder in folders) {
      if (!matcher(folder.relativePath)) {
        continue;
      }
      ids.add(folder.folderIdentifier);
      count += folder.itemCount;
      bestCover = _pickLowerRank(bestCover, folder.cover);
    }
    return AndroidSystemAlbumMatch(
      spec: spec,
      folderIdentifiers: ids,
      itemCount: count,
      cover: bestCover,
      usesVideoMatch: false,
    );
  }

  static AndroidSystemAlbumMatch _evaluateScreenRecordings(
    AndroidSystemAlbumSpec spec,
    AndroidFolderCatalog catalog,
  ) {
    final ids = <String>[];
    var count = 0;
    AndroidCover? bestCover;

    for (final folder in catalog.folders) {
      if (!matchesScreenRecordingFolder(folder.relativePath)) {
        continue;
      }
      ids.add(folder.folderIdentifier);
      count += folder.itemCount;
      bestCover = _pickLowerRank(bestCover, folder.cover);
    }

    // screenRecordingVideoMatch targets exact `Movies/`, whose leaf cannot
    // match the `screenrecord` folder rule, so counts never overlap.
    count += catalog.matchedVideoCount;
    bestCover = _pickLowerRank(bestCover, catalog.newestMatchedVideo);

    return AndroidSystemAlbumMatch(
      spec: spec,
      folderIdentifiers: ids,
      itemCount: count,
      cover: bestCover,
      usesVideoMatch: true,
    );
  }

  static AndroidCover? _pickLowerRank(
    AndroidCover? current,
    AndroidCover? candidate,
  ) {
    if (candidate == null) {
      return current;
    }
    if (current == null || candidate.rank < current.rank) {
      return candidate;
    }
    return current;
  }

  @override
  bool isAllowedSubtype(int subtype) {
    for (final entry in entries) {
      if (entry.subtype == subtype) {
        return entry.enabled;
      }
    }
    return false;
  }

  @override
  List<T> sortForDisplay<T>(
    List<T> items, {
    required int Function(T item) subtypeOf,
  }) {
    int rank(int subtype) {
      for (var i = 0; i < entries.length; i++) {
        if (entries[i].subtype == subtype) {
          return i;
        }
      }
      return 1000 + subtype;
    }

    final copy = List<T>.from(items);
    copy.sort((a, b) {
      final ra = rank(subtypeOf(a));
      final rb = rank(subtypeOf(b));
      if (ra != rb) {
        return ra.compareTo(rb);
      }
      return subtypeOf(a).compareTo(subtypeOf(b));
    });
    return copy;
  }
}
