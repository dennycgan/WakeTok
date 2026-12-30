import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/domain/presentation/presentation_file_path_repository.dart';
import 'package:waketok/domain/presentation/presentation_metadata_repository.dart';

/// Bound at composition root ([PhotoLibraryGateway]).
final presentationMetadataRepositoryProvider =
    Provider<PresentationMetadataRepository>((ref) {
  throw UnimplementedError(
    'presentationMetadataRepositoryProvider must be overridden at '
    'the composition root',
  );
});

/// Optional folder-path reader for the "…" half-sheet (Cap A5.1).
///
/// `null` on iOS: no path row and no extra async work.
/// Overridden on Android in `lib/main.dart` to [AndroidMediaMutationGateway].
final presentationFilePathRepositoryProvider =
    Provider<PresentationFilePathRepository?>((ref) => null);
