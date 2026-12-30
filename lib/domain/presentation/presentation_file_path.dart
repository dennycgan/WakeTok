/// Folder path of one media item for the "…" half-sheet (Cap A5.1).
///
/// Does not include the file name. [relativePath] keeps the host/MediaStore
/// value (often with a trailing slash); display formatting strips edge slashes.
class PresentationFilePath {
  const PresentationFilePath({
    required this.onRemovableVolume,
    required this.relativePath,
  });

  /// True when the item is on a removable volume (for example an SD card).
  final bool onRemovableVolume;

  /// Host folder path; may include a trailing slash. Empty or slash-only means
  /// the item sits at the volume root.
  final String relativePath;
}

/// Builds the half-sheet path value: storage label, optional `/`, then the
/// folder path without leading or trailing slashes. No file name.
String formatPresentationFilePathDisplay({
  required String storageLabel,
  required String relativePath,
}) {
  final trimmed = _trimEdgeSlashes(relativePath);
  if (trimmed.isEmpty) {
    return storageLabel;
  }
  return '$storageLabel/$trimmed';
}

/// Inserts a zero-width space after each `/` so soft wrap prefers breaks there
/// without adding a visible character.
String withPreferentialSlashBreaks(String pathDisplay) {
  return pathDisplay.replaceAll('/', '/\u200B');
}

String _trimEdgeSlashes(String value) {
  var start = 0;
  var end = value.length;
  while (start < end && value.codeUnitAt(start) == 0x2F) {
    start += 1;
  }
  while (end > start && value.codeUnitAt(end - 1) == 0x2F) {
    end -= 1;
  }
  if (start == 0 && end == value.length) {
    return value;
  }
  return value.substring(start, end);
}
