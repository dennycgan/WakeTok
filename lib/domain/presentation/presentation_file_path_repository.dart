import 'package:waketok/domain/presentation/presentation_file_path.dart';

/// Reads the folder path for the "…" half-sheet (Android Cap A5.1).
///
/// Bound only on Android; iOS leaves the provider null so the path row is
/// omitted and no extra host call runs.
abstract class PresentationFilePathRepository {
  /// Folder path for [assetIdentifier]. Throws host errors unchanged.
  Future<PresentationFilePath> requestPresentationFilePath(
    String assetIdentifier,
  );
}
