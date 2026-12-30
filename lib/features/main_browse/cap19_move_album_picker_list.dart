import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/source/asset_source.dart';
import 'package:waketok/features/main_browse/cap19_album_cover_thumbnail.dart';
import 'package:waketok/features/main_browse/cap19_browse_toast.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/cap19_move_to_album_controller.dart';
import 'package:waketok/features/main_browse/cap19_panel_host_context.dart';
import 'package:waketok/features/main_browse/composition_source_labels.dart';
import 'package:waketok/features/main_browse/still_in_library_dialogs.dart';
import 'package:waketok/l10n/app_localizations.dart';

/// Full-access Move to Album picker (Cap A5.2).
class Cap19MoveAlbumPickerList extends ConsumerStatefulWidget {
  const Cap19MoveAlbumPickerList({
    super.key,
    required this.lockedAssetId,
  });

  final String lockedAssetId;

  @override
  ConsumerState<Cap19MoveAlbumPickerList> createState() =>
      _Cap19MoveAlbumPickerListState();
}

class _Cap19MoveAlbumPickerListState
    extends ConsumerState<Cap19MoveAlbumPickerList> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final notifier = ref.read(cap19MovePickerProvider.notifier);
      notifier.bindLockedAsset(widget.lockedAssetId);
      return notifier.loadTargets();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    final picker = ref.watch(cap19MovePickerProvider);
    final bodyStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: tokens.onMedia,
        );
    final mutedStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: tokens.onMediaMuted,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        switch (picker.phase) {
          Cap19MovePickerPhase.loading => const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: CircularProgressIndicator(
                  key: Key('cap19MoveAlbumPickerLoading'),
                ),
              ),
            ),
          Cap19MovePickerPhase.listError => Column(
              key: const Key('cap19MoveAlbumPickerListError'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.cap19PanelAddToAlbumListError, style: bodyStyle),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    key: const Key('cap19MoveAlbumPickerRetry'),
                    onPressed: picker.isMoving
                        ? null
                        : () => ref
                            .read(cap19MovePickerProvider.notifier)
                            .loadTargets(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.onMedia,
                      side: BorderSide(
                        color: tokens.onMedia.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(l10n.cap19PanelAddToAlbumRetry),
                  ),
                ),
              ],
            ),
          Cap19MovePickerPhase.empty => Text(
              key: const Key('cap19MoveAlbumPickerEmpty'),
              picker.isVideo
                  ? l10n.capA5MoveTargetsEmptyVideo
                  : l10n.capA5MoveTargetsEmptyPhoto,
              style: bodyStyle,
            ),
          Cap19MovePickerPhase.loaded => _MoveAlbumList(
              albums: picker.albums,
              currentFolderId: picker.currentFolderId,
              movingFolderId: picker.movingFolderId,
              footer: Text(
                picker.isVideo
                    ? l10n.capA5MoveTargetsFooterVideo
                    : l10n.capA5MoveTargetsFooterPhoto,
                key: const Key('cap19MoveAlbumPickerFooter'),
                style: mutedStyle,
              ),
            ),
        },
      ],
    );
  }
}

class _MoveAlbumList extends ConsumerWidget {
  const _MoveAlbumList({
    required this.albums,
    required this.currentFolderId,
    required this.movingFolderId,
    required this.footer,
  });

  final List<AssetSource> albums;
  final String? currentFolderId;
  final String? movingFolderId;
  final Widget footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    final bodyStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: tokens.onMedia,
        );
    final mutedStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: tokens.onMediaMuted,
        );
    const coverSize = kCap19PanelRowThumbnailSize;
    final busy = movingFolderId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListView.separated(
          key: const Key('cap19MoveAlbumPickerList'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: albums.length,
          separatorBuilder: (context, index) => Divider(
            height: 1,
            color: tokens.onMedia.withValues(alpha: 0.12),
          ),
          itemBuilder: (context, index) {
            final album = albums[index];
            final isCurrent = album.id == currentFolderId;
            final rowBusy = movingFolderId == album.id;
            final label = assetSourceDisplayLabel(l10n, album);
            return ListTile(
              key: Key('cap19MoveAlbumPickerRow-${album.id}'),
              contentPadding: EdgeInsets.zero,
              leading: Cap19AlbumCoverThumbnail(
                albumId: album.id,
                size: coverSize,
              ),
              title: Text(label, style: bodyStyle),
              subtitle: isCurrent
                  ? Text(
                      l10n.capA5MoveCurrentAlbumBadge,
                      key: Key('cap19MoveAlbumCurrentBadge-${album.id}'),
                      style: mutedStyle,
                    )
                  : null,
              trailing: rowBusy
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              enabled: !busy && !isCurrent,
              onTap: (!busy && !isCurrent)
                  ? () => _onAlbumTap(context, ref, album, label)
                  : null,
            );
          },
        ),
        const SizedBox(height: 12),
        footer,
      ],
    );
  }

  Future<void> _onAlbumTap(
    BuildContext context,
    WidgetRef ref,
    AssetSource album,
    String albumLabel,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final hostContext = Cap19PanelHostContext.of(context);
    final outcome = await ref
        .read(cap19MovePickerProvider.notifier)
        .moveToFolder(album.id);
    if (!context.mounted) {
      return;
    }
    switch (outcome.outcome) {
      case Cap19MoveOutcome.success:
        if (ModalRoute.isCurrentOf(context) ?? false) {
          Navigator.of(context).pop();
        }
        showCapA5MoveSuccessToast(hostContext, l10n, albumLabel);
      case Cap19MoveOutcome.successRenamed:
        if (ModalRoute.isCurrentOf(context) ?? false) {
          Navigator.of(context).pop();
        }
        showCapA5MoveSuccessRenamedToast(
          hostContext,
          l10n,
          albumLabel,
          outcome.result?.newDisplayName ?? '',
        );
      case Cap19MoveOutcome.cancelled:
      case Cap19MoveOutcome.ignored:
        break;
      case Cap19MoveOutcome.missing:
        await showStillInLibraryUnavailableDialog(
          ref: ref,
          context: context,
        );
      case Cap19MoveOutcome.failed:
        showCapA5MoveErrorToast(hostContext, l10n);
    }
  }
}
