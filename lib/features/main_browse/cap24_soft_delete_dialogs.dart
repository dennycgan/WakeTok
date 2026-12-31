import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/presentation/presentation_media_kind.dart';
import 'package:waketok/features/library_smoke/android_delete_providers.dart';
import 'package:waketok/features/library_smoke/asset_soft_delete_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/saved_pool_dialogs.dart';
import 'package:waketok/features/main_browse/still_in_library_gate.dart';
import 'package:waketok/l10n/app_localizations.dart';

/// Cap 24 soft-delete / Cap A5.3 permanent-delete Host outcome.
enum Cap24SoftDeleteOutcome {
  /// Cap 23 gate denied, missing id, current id drifted, or widget unmounted.
  dismissed,

  /// Host delete succeeded for [Cap24SoftDeleteResult.assetId].
  success,

  /// Host returned `operationCancelled`, or the in-app confirm was cancelled.
  operationCancelled,

  /// Host / probe failure that should show failure toast.
  failed,
}

/// Result of [runCap24SoftDelete], including the id captured at tap time.
class Cap24SoftDeleteResult {
  const Cap24SoftDeleteResult(this.outcome, {this.assetId});

  final Cap24SoftDeleteOutcome outcome;

  /// Set on [Cap24SoftDeleteOutcome.success] — always the id captured at tap.
  final String? assetId;
}

/// Cap 23 still-in-library gate, optional Android confirm, then Host delete.
///
/// [onHostStarting] fires after the gate (and Android confirm) pass and before
/// the Host await so the half-sheet can show busy only for the Host window.
Future<Cap24SoftDeleteResult> runCap24SoftDelete({
  required BuildContext context,
  required WidgetRef ref,
  VoidCallback? onHostStarting,
}) async {
  // Cap A5.3 / Cap 24: capture at tap; every later step uses this id.
  final capturedId = ref.read(mainBrowseCurrentAssetIdProvider);
  if (capturedId == null || capturedId.isEmpty) {
    return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.dismissed);
  }

  final allowed = await ensureCurrentAssetStillInLibraryForMutation(
    ref: ref,
    context: context,
  );
  if (!context.mounted) {
    return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.dismissed);
  }
  if (!allowed) {
    return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.dismissed);
  }
  if (ref.read(mainBrowseCurrentAssetIdProvider) != capturedId) {
    return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.dismissed);
  }

  final androidDelete = ref.read(androidDeleteRepositoryProvider);
  if (androidDelete != null) {
    final PresentationMediaKind kind;
    try {
      final meta = await ref
          .read(presentationMetadataRepositoryProvider)
          .requestPresentationMetadata(capturedId);
      kind = meta.mediaKind;
    } on Object {
      return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.failed);
    }
    if (!context.mounted) {
      return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.dismissed);
    }
    if (kind == PresentationMediaKind.unknown) {
      return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.failed);
    }
    if (ref.read(mainBrowseCurrentAssetIdProvider) != capturedId) {
      return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.dismissed);
    }

    final confirmed = await showCapA5DeleteConfirmDialog(
      context: context,
      isVideo: kind == PresentationMediaKind.video,
    );
    if (!context.mounted) {
      return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.dismissed);
    }
    if (!confirmed) {
      return const Cap24SoftDeleteResult(
        Cap24SoftDeleteOutcome.operationCancelled,
      );
    }

    onHostStarting?.call();
    try {
      await androidDelete.deleteAsset(capturedId);
      return Cap24SoftDeleteResult(
        Cap24SoftDeleteOutcome.success,
        assetId: capturedId,
      );
    } on PlatformException catch (e) {
      if (e.code == AppError.operationCancelled.name) {
        return const Cap24SoftDeleteResult(
          Cap24SoftDeleteOutcome.operationCancelled,
        );
      }
      return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.failed);
    } on Object {
      return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.failed);
    }
  }

  onHostStarting?.call();
  try {
    await ref.read(assetSoftDeleteRepositoryProvider).softDeleteAsset(
          capturedId,
        );
    return Cap24SoftDeleteResult(
      Cap24SoftDeleteOutcome.success,
      assetId: capturedId,
    );
  } on PlatformException catch (e) {
    if (e.code == AppError.operationCancelled.name) {
      return const Cap24SoftDeleteResult(
        Cap24SoftDeleteOutcome.operationCancelled,
      );
    }
    return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.failed);
  } on Object {
    return const Cap24SoftDeleteResult(Cap24SoftDeleteOutcome.failed);
  }
}

/// Cap A5.3 in-app permanent-delete confirm. Looks like the Saved-pool delete
/// dialog; the confirm action uses [WakeTokTokens.destructive].
///
/// Barrier tap and system back both mean Cancel (`false`).
Future<bool> showCapA5DeleteConfirmDialog({
  required BuildContext context,
  required bool isVideo,
}) async {
  final darkTheme = waketokTheme(Brightness.dark);
  final tokens = darkTheme.extension<WakeTokTokens>()!;
  final l10n = AppLocalizations.of(context)!;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return Theme(
        data: darkTheme,
        child: browseSavedPoolAlertDialog(
          key: const Key('capA5DeleteConfirmDialog'),
          tokens: tokens,
          title: Text(l10n.capA5DeleteConfirmTitle),
          content: Text(
            isVideo
                ? l10n.capA5DeleteConfirmBodyVideo
                : l10n.capA5DeleteConfirmBodyPhoto,
          ),
          actions: [
            TextButton(
              key: const Key('capA5DeleteConfirmCancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              style: TextButton.styleFrom(
                foregroundColor: tokens.onMediaMuted,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(48, 40),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: Text(
                l10n.capA5DeleteConfirmCancel,
                style: tokens.labelOnMedia.copyWith(
                  color: tokens.onMediaMuted,
                  inherit: false,
                ),
              ),
            ),
            TextButton(
              key: const Key('capA5DeleteConfirmAction'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: tokens.destructive,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(48, 40),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: Text(
                l10n.capA5DeletePermanently,
                style: tokens.labelOnMedia.copyWith(
                  color: tokens.destructive,
                  inherit: false,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
  return confirmed ?? false;
}
