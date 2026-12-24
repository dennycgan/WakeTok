import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A0.3: `lib/features/**` must not add platform checks (ADR-A002).
///
/// Platform differences are injected from `lib/main.dart`. Features only read
/// capability values. The scan reads each `.dart` file as raw text and counts:
/// `defaultTargetPlatform`, whole-word `TargetPlatform` (not the occurrence
/// inside `defaultTargetPlatform`), `Platform.is…`, and
/// `Platform.operatingSystem…`.
///
/// `Platform.environment`, a `dart:io` import, and comments such as
/// "Platform View" are not platform checks.
///
/// Known exceptions are listed below with an exact count. An unlisted file
/// must have zero matches. A listed file must keep exactly that count: a
/// higher count is a new check; a lower count means the listed number must
/// be reduced, or the row removed when the count reaches zero. A missing
/// listed file, or a scan of 0 files, fails.
///
/// ADR-A002 is recorded on the `android` branch in
/// `docs/android/DECISIONS.md`. It is not on `main`.
void main() {
  final packageRoot = _findPackageRoot();
  final featuresRoot = Directory('${packageRoot.path}/lib/features');

  test(
    'architecture: lib/features platform checks match the exact allowlist',
    () {
      final files = _dartFilesUnder(featuresRoot);
      expect(
        files,
        isNotEmpty,
        reason:
            'platform check guard scanned 0 files under lib/features. '
            'The test must fail rather than skip when nothing was checked.',
      );
      final pathToSource = <String, String>{
        for (final file in files) _posixRel(packageRoot, file): file.readAsStringSync(),
      };
      final violations = collectPlatformCheckViolations(pathToSource);
      expect(violations, isEmpty, reason: violations.join('\n'));
    },
  );

  test('sample: unlisted file with defaultTargetPlatform is reported', () {
    final violations = collectPlatformCheckViolations({
      ..._compliantAllowlistSources(),
      'lib/features/example.dart':
          'final platform = defaultTargetPlatform;\n',
    });
    expect(
      violations.any(
        (v) =>
            v.contains('lib/features/example.dart:1:') &&
            v.contains('not on the allowlist'),
      ),
      isTrue,
      reason: violations.join('\n'),
    );
  });

  test(
    'sample: Theme.of(context).platform == TargetPlatform.iOS is reported',
    () {
      final violations = collectPlatformCheckViolations({
        ..._compliantAllowlistSources(),
        'lib/features/example.dart':
            'final isIos = Theme.of(context).platform == TargetPlatform.iOS;\n',
      });
      expect(
        violations.any(
          (v) =>
              v.contains('lib/features/example.dart:1:') &&
              v.contains('TargetPlatform') &&
              v.contains('not on the allowlist'),
        ),
        isTrue,
        reason: violations.join('\n'),
      );
    },
  );

  test('sample: Platform.isAndroid is reported', () {
    final violations = collectPlatformCheckViolations({
      ..._compliantAllowlistSources(),
      'lib/features/example.dart': 'final android = Platform.isAndroid;\n',
    });
    expect(
      violations.any(
        (v) =>
            v.contains('lib/features/example.dart:1:') &&
            v.contains('Platform.isAndroid') &&
            v.contains('not on the allowlist'),
      ),
      isTrue,
      reason: violations.join('\n'),
    );
  });

  test('sample: Platform.operatingSystem is reported', () {
    final violations = collectPlatformCheckViolations({
      ..._compliantAllowlistSources(),
      'lib/features/example.dart':
          'final os = Platform.operatingSystem;\n',
    });
    expect(
      violations.any(
        (v) =>
            v.contains('lib/features/example.dart:1:') &&
            v.contains('Platform.operatingSystem') &&
            v.contains('not on the allowlist'),
      ),
      isTrue,
      reason: violations.join('\n'),
    );
  });

  test('sample: allowlisted file with one extra match fails', () {
    final sources = _compliantAllowlistSources();
    sources['lib/features/main_browse/vertical_media_feed.dart'] =
        '${sources['lib/features/main_browse/vertical_media_feed.dart']}'
        'final extra = defaultTargetPlatform;\n';
    final violations = collectPlatformCheckViolations(sources);
    expect(
      violations.any(
        (v) =>
            v.contains('lib/features/main_browse/vertical_media_feed.dart') &&
            v.contains('count increased'),
      ),
      isTrue,
      reason: violations.join('\n'),
    );
  });

  test('sample: allowlisted file with one fewer match fails', () {
    final sources = _compliantAllowlistSources();
    sources['lib/features/library_smoke/playback_pipeline_probe.dart'] =
        'final platform = defaultTargetPlatform;\n';
    final violations = collectPlatformCheckViolations(sources);
    expect(
      violations.any(
        (v) =>
            v.contains(
              'lib/features/library_smoke/playback_pipeline_probe.dart',
            ) &&
            v.contains('count decreased') &&
            v.contains('Reduce the allowlist'),
      ),
      isTrue,
      reason: violations.join('\n'),
    );
  });

  test('sample: missing allowlisted file fails', () {
    final sources = _compliantAllowlistSources()
      ..remove('lib/features/main_browse/cap19_favorites_platform_icon.dart');
    final violations = collectPlatformCheckViolations(sources);
    expect(
      violations.any(
        (v) =>
            v.contains(
              'lib/features/main_browse/cap19_favorites_platform_icon.dart',
            ) &&
            v.contains('allowlisted file is missing'),
      ),
      isTrue,
      reason: violations.join('\n'),
    );
  });

  test('sample: scanning 0 files fails', () {
    final violations = collectPlatformCheckViolations(const {});
    expect(
      violations.any((v) => v.contains('scanned 0 files')),
      isTrue,
      reason: violations.join('\n'),
    );
  });

  test('sample: Platform.environment alone is allowed', () {
    final violations = collectPlatformCheckViolations({
      ..._compliantAllowlistSources(),
      'lib/features/example.dart':
          "final testing = Platform.environment.containsKey('FLUTTER_TEST');\n",
    });
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('sample: allowlisted files with the exact counts pass', () {
    final violations = collectPlatformCheckViolations(
      _compliantAllowlistSources(),
    );
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}

const platformCheckAllowlist = <String, int>{
  'lib/features/library_smoke/playback_pipeline_probe.dart': 2,
  'lib/features/main_browse/cap19_favorites_platform_icon.dart': 7,
  'lib/features/main_browse/vertical_media_feed.dart': 4,
};

final _defaultTargetPlatform = RegExp(r'\bdefaultTargetPlatform\b');
final _targetPlatform = RegExp(r'\bTargetPlatform\b');
final _platformIs = RegExp(r'\bPlatform\.is[A-Za-z]+\b');
final _platformOperatingSystem = RegExp(r'\bPlatform\.operatingSystem\w*');

const _fixHint =
    'Inject the capability from lib/main.dart; features must only read '
    'the injected value.';

/// Pure scan: [pathToSource] maps a posix path to file text.
List<String> collectPlatformCheckViolations(Map<String, String> pathToSource) {
  if (pathToSource.isEmpty) {
    return [
      'platform check guard scanned 0 files. The test must fail rather '
          'than skip when nothing was checked.',
    ];
  }

  final violations = <String>[];
  for (final path in platformCheckAllowlist.keys) {
    if (!pathToSource.containsKey(path)) {
      violations.add(
        '$path: platform check guard: allowlisted file is missing. '
        'Restore the file or remove its allowlist row after the checks '
        'are gone.',
      );
    }
  }

  final paths = pathToSource.keys.toList()..sort();
  for (final path in paths) {
    final source = pathToSource[path]!;
    final matches = _platformCheckMatches(source);
    final expected = platformCheckAllowlist[path];
    if (expected == null) {
      for (final match in matches) {
        violations.add(
          '$path:${match.line}: platform check guard: `${match.token}` is '
          'not on the allowlist. $_fixHint',
        );
      }
      continue;
    }
    if (matches.length == expected) continue;
    final locations = matches
        .map((match) => '$path:${match.line} `${match.token}`')
        .join(', ');
    if (matches.length > expected) {
      violations.add(
        '$path: platform check guard: count increased from $expected to '
        '${matches.length}. $_fixHint Found: $locations',
      );
    } else {
      violations.add(
        '$path: platform check guard: count decreased from $expected to '
        '${matches.length}. Reduce the allowlist number to '
        '${matches.length}'
        '${matches.isEmpty ? ', or remove the row if the count is 0' : ''}. '
        'Found: $locations',
      );
    }
  }
  return violations;
}

class _Match {
  const _Match(this.line, this.token);
  final int line;
  final String token;
}

List<_Match> _platformCheckMatches(String source) {
  final found = <_Match>[];
  void addAll(RegExp pattern) {
    for (final match in pattern.allMatches(source)) {
      found.add(_Match(_lineNumber(source, match.start), match.group(0)!));
    }
  }

  addAll(_defaultTargetPlatform);
  addAll(_targetPlatform);
  addAll(_platformIs);
  addAll(_platformOperatingSystem);
  found.sort((a, b) => a.line.compareTo(b.line));
  return found;
}

Map<String, String> _compliantAllowlistSources() {
  return {
    'lib/features/library_smoke/playback_pipeline_probe.dart':
        'if (defaultTargetPlatform == TargetPlatform.iOS) {}\n',
    'lib/features/main_browse/cap19_favorites_platform_icon.dart': '''
switch (defaultTargetPlatform) {
  case TargetPlatform.iOS:
  case TargetPlatform.macOS:
  case TargetPlatform.android:
  case TargetPlatform.fuchsia:
  case TargetPlatform.linux:
  case TargetPlatform.windows:
    break;
}
''',
    'lib/features/main_browse/vertical_media_feed.dart': '''
child: defaultTargetPlatform == TargetPlatform.iOS
child: defaultTargetPlatform == TargetPlatform.iOS
''',
  };
}

List<File> _dartFilesUnder(Directory root) {
  if (!root.existsSync()) return const [];
  return root
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();
}

String _posixRel(Directory packageRoot, File file) {
  return file.path
      .substring(packageRoot.path.length + 1)
      .replaceAll(r'\', '/');
}

int _lineNumber(String source, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < source.length; i++) {
    if (source.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}

Directory _findPackageRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('pubspec.yaml not found from ${Directory.current.path}');
    }
    dir = parent;
  }
}
