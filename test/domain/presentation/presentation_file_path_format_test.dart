import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/domain/presentation/presentation_file_path.dart';

void main() {
  group('formatPresentationFilePathDisplay', () {
    test('joins storage label and trimmed folder path', () {
      expect(
        formatPresentationFilePathDisplay(
          storageLabel: 'Internal storage',
          relativePath: 'DCIM/Camera/',
        ),
        'Internal storage/DCIM/Camera',
      );
      expect(
        formatPresentationFilePathDisplay(
          storageLabel: 'SD card',
          relativePath: '/Movies/Trips/2024/',
        ),
        'SD card/Movies/Trips/2024',
      );
    });

    test('volume root keeps only the storage label', () {
      expect(
        formatPresentationFilePathDisplay(
          storageLabel: 'Internal storage',
          relativePath: '/',
        ),
        'Internal storage',
      );
      expect(
        formatPresentationFilePathDisplay(
          storageLabel: 'SD card',
          relativePath: '',
        ),
        'SD card',
      );
    });
  });

  test('withPreferentialSlashBreaks inserts zero-width spaces after slashes',
      () {
    const raw = 'SD card/Movies/Trips';
    final withBreaks = withPreferentialSlashBreaks(raw);
    expect(withBreaks, 'SD card/\u200BMovies/\u200BTrips');
    expect(withBreaks.replaceAll('\u200B', ''), raw);
  });
}
