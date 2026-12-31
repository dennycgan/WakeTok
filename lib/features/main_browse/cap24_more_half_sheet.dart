import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/browse_l2_ready_session.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/presentation/presentation_file_path.dart';
import 'package:waketok/domain/presentation/presentation_metadata.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/android_delete_providers.dart';
import 'package:waketok/features/library_smoke/android_move_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';
import 'package:waketok/features/main_browse/cap19_actions_half_sheet.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/cap24_browse_toast.dart';
import 'package:waketok/features/main_browse/cap24_minute_landmark.dart';
import 'package:waketok/features/main_browse/cap24_more_panel_open.dart';
import 'package:waketok/features/main_browse/cap24_panel_host_context.dart';
import 'package:waketok/features/main_browse/cap24_soft_delete_dialogs.dart';
import 'package:waketok/features/main_browse/anchored_info_bubble.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/playback_coordinator_provider.dart';
import 'package:waketok/features/main_browse/presentation_size_cache.dart';
import 'package:waketok/features/main_browse/presentation_size_format.dart';
import 'package:waketok/features/main_browse/still_in_library_gate.dart';
import 'package:waketok/l10n/app_localizations.dart';

/// Vertical gap between "…" half-sheet meta blocks (Cap 26.4).
const double kCap24MoreSheetMetaBlockGap = 16;

/// Gap between a meta row title and its value line (both File size and
/// Saved time — optical, not inflated by the timezone `i` hit target).
const double kCap24MoreSheetTitleValueGap = 4;

/// Layout width reserved for the timezone `i` control in the value row.
const double kCap24MoreSheetTimezoneInfoLayoutWidth = 36;

/// Minimum tap target for timezone `i` (overflows the value-line height).
const double kCap24MoreSheetTimezoneInfoHit = 44;

/// Opens the Cap 24 more half-sheet (meta rows + Add to Album + Delete).
Future<void> showCap24MoreHalfSheet(BuildContext context) {
  final darkTheme = waketokTheme(Brightness.dark);
  final tokens = darkTheme.extension<WakeTokTokens>()!;
  final hostContext = context;
  final panelOpen = ProviderScope.containerOf(context)
      .read(cap24MorePanelOpenProvider.notifier);
  panelOpen.setOpen(true);

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    // Drag-dismiss off: PopScope on the sheet owns Host-busy non-dismiss.
    // Idle dismiss = barrier tap / system back (when !hostBusy).
    enableDrag: false,
    isDismissible: true,
    barrierColor: tokens.feedBackground.withValues(
      alpha: kCap19ActionsHalfSheetBarrierOpacity,
    ),
    backgroundColor: Colors.transparent,
    builder: (context) => Cap24PanelHostContext(
      hostContext: hostContext,
      child: Theme(
        data: darkTheme,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          child: ColoredBox(
            color: tokens.mediaSheetSurface.withValues(
              alpha: kCap19ActionsHalfSheetTintOpacity,
            ),
            child: const Cap24MoreHalfSheet(),
          ),
        ),
      ),
    ),
  ).whenComplete(() => panelOpen.setOpen(false));
}

class Cap24MoreHalfSheet extends ConsumerStatefulWidget {
  const Cap24MoreHalfSheet({super.key});

  @override
  ConsumerState<Cap24MoreHalfSheet> createState() => _Cap24MoreHalfSheetState();
}

class _Cap24MoreHalfSheetState extends ConsumerState<Cap24MoreHalfSheet> {
  Cap24MinuteLandmark? _landmark;
  var _landmarkResolved = false;
  var _sizeRequestGen = 0;
  /// Cap 37: display file name; null after resolve means unavailable ("—").
  String? _fileName;
  var _fileNameResolved = false;
  /// Cap A5.1: folder path display; null after resolve means unavailable ("—").
  /// Only used when [presentationFilePathRepositoryProvider] is non-null.
  String? _filePath;
  var _filePathResolved = false;
  var _hostBusy = false;
  var _deleteLatch = false;
  /// Cap 26.5: blocks re-entrant Add → Cap23 → pop → Cap19 until settle.
  var _addToAlbumLatch = false;
  AnchoredInfoBubbleHandle? _timezoneNoteBubble;
  final GlobalKey _timezoneInfoAnchorKey = GlobalKey();
  /// Barrier dismiss + IconButton can both see the same tap (translucent
  /// barrier). Consume one reopen attempt so re-tap i only closes.
  var _suppressTimezoneInfoReopen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _loadLandmark();
      _loadFileName();
      _loadFilePath();
      _requestSizeIfNeeded();
      if (ref.read(mainBrowseCurrentAssetLayer2DisplayReadyProvider)) {
        _requestSizeIfNeeded(refreshResolvedNil: true);
      }
    });
  }

  @override
  void dispose() {
    _dismissTimezoneNoteBubble(notify: false);
    super.dispose();
  }

  void _dismissTimezoneNoteBubble({bool notify = true}) {
    _timezoneNoteBubble?.dismiss(notify: notify);
    _timezoneNoteBubble = null;
  }

  void _toggleTimezoneNoteBubble() {
    if (_timezoneNoteBubble?.isShowing == true) {
      _dismissTimezoneNoteBubble();
      setState(() {});
      return;
    }
    if (_suppressTimezoneInfoReopen) {
      _suppressTimezoneInfoReopen = false;
      return;
    }
    // Latch (includes Host busy / Add in flight): never open — avoids
    // bubble vs PopScope fights.
    if (_deleteLatch || _addToAlbumLatch) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    // Cap 24 half-sheet stays Brightness.dark — keep historical on-media
    // label size for the honesty note (Settings uses chrome body instead).
    final noteStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: tokens.onSurface,
          height: 1.35,
        );
    _timezoneNoteBubble = showAnchoredInfoBubble(
      context: context,
      anchorKey: _timezoneInfoAnchorKey,
      message: l10n.cap24SoftDeleteSheetMinuteTimezoneNote,
      textStyle: noteStyle,
      bubbleKey: const Key('cap24SoftDeleteSheetMinuteTimezoneNote'),
      barrierKey: const Key('cap24SoftDeleteSheetMinuteTimezoneNoteBarrier'),
      onDismissed: () {
        _timezoneNoteBubble = null;
        _suppressTimezoneInfoReopen = true;
        if (mounted) {
          setState(() {});
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _suppressTimezoneInfoReopen = false;
        });
      },
    );
    setState(() {});
  }

  Future<void> _loadLandmark() async {
    final assetId = ref.read(mainBrowseCurrentAssetIdProvider);
    if (assetId == null || assetId.isEmpty) {
      if (!mounted) {
        return;
      }
      setState(() {
        _landmark = null;
        _landmarkResolved = true;
      });
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final loader = ref.read(cap24MinuteLandmarkLoaderProvider);
    Cap24MinuteLandmark? result;
    try {
      result = await loader(
        l10n: l10n,
        assetIdentifier: assetId,
      );
    } on Object {
      result = null;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _landmark = result;
      _landmarkResolved = true;
    });
  }

  /// Cap 37: read the current item's file name once, when the sheet opens.
  /// No cache and no Layer 2 refresh. Failure or null shows "—".
  Future<void> _loadFileName() async {
    final assetId = ref.read(mainBrowseCurrentAssetIdProvider);
    String? result;
    if (assetId != null && assetId.isNotEmpty) {
      try {
        result = await ref
            .read(presentationMetadataRepositoryProvider)
            .requestPresentationFileName(assetId);
      } on Object {
        result = null;
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _fileName = (result == null || result.isEmpty) ? null : result;
      _fileNameResolved = true;
    });
  }

  String _fileNameValueText(AppLocalizations l10n) {
    if (!_fileNameResolved) {
      return '';
    }
    return _fileName ?? l10n.cap24MoreSheetUnavailableValue;
  }

  /// Cap A5.1: read the folder path once when the sheet opens (Android only).
  /// Skips entirely when the path repository provider is null (iOS).
  Future<void> _loadFilePath() async {
    final repo = ref.read(presentationFilePathRepositoryProvider);
    if (repo == null) {
      return;
    }
    final assetId = ref.read(mainBrowseCurrentAssetIdProvider);
    final l10n = AppLocalizations.of(context)!;
    String? result;
    if (assetId != null && assetId.isNotEmpty) {
      try {
        final path = await repo.requestPresentationFilePath(assetId);
        final storageLabel = path.onRemovableVolume
            ? l10n.sourceLocationSdCard
            : l10n.sourceLocationInternalStorage;
        result = formatPresentationFilePathDisplay(
          storageLabel: storageLabel,
          relativePath: path.relativePath,
        );
      } on Object {
        result = null;
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _filePath = (result == null || result.isEmpty) ? null : result;
      _filePathResolved = true;
    });
  }

  String _filePathValueText(AppLocalizations l10n) {
    if (!_filePathResolved) {
      return '';
    }
    final raw = _filePath ?? l10n.cap24MoreSheetUnavailableValue;
    return withPreferentialSlashBreaks(raw);
  }

  /// Cap 26.4: request only when shared cache lacks non-null bytes.
  /// Open skips when already [PresentationSizeEntry.resolved] (incl. nil → "—").
  /// L2-ready may set [refreshResolvedNil] to re-ask after a nil resolve.
  /// Results write through [presentationSizeCacheProvider.apply] (keepExisting).
  Future<void> _requestSizeIfNeeded({bool refreshResolvedNil = false}) async {
    final assetId = ref.read(mainBrowseCurrentAssetIdProvider);
    if (assetId == null || assetId.isEmpty) {
      return;
    }
    final existing = ref.read(presentationSizeCacheProvider)[assetId];
    if (existing?.fileSizeBytes != null) {
      return;
    }
    if (existing?.resolved == true && !refreshResolvedNil) {
      return;
    }

    final gen = ++_sizeRequestGen;
    final repo = ref.read(presentationMetadataRepositoryProvider);
    final cache = ref.read(presentationSizeCacheProvider.notifier);
    PresentationFileSize size;
    try {
      size = await repo.requestPresentationFileSize(assetId);
      final raw = size.fileSizeBytes;
      if (raw != null && raw < 0) {
        size = PresentationFileSize(
          assetIdentifier: assetId,
          fileSizeBytes: null,
          fileSizeSemantics: size.fileSizeSemantics,
        );
      }
    } on Object {
      size = PresentationFileSize(assetIdentifier: assetId);
    }
    // Apply even if the sheet was dismissed — session cache outlives the sheet.
    // Do not touch [ref] after the await (widget may be unmounted).
    if (gen != _sizeRequestGen) {
      return;
    }
    cache.apply(assetId, size);
  }

  /// Cap 26.5: Cap 23 gate → dismiss "…" → existing Cap 19 sheet (ADR-052 D9).
  Future<void> _onAddToAlbum() async {
    if (_addToAlbumLatch || _deleteLatch) {
      return;
    }
    _addToAlbumLatch = true;
    _dismissTimezoneNoteBubble();
    setState(() {});

    var clearLatch = true;
    try {
      final allowed = await ensureCurrentAssetStillInLibraryForMutation(
        ref: ref,
        context: context,
      );
      if (!mounted || !allowed) {
        return;
      }
      final access = ref.read(photosAuthorizationProvider).asData?.value;
      if (access != PhotosAccess.full && access != PhotosAccess.limited) {
        return;
      }
      final resolvedAccess = access!;
      final hostContext = Cap24PanelHostContext.of(context);
      // Success path: leave latch set while the sheet pops (same class as
      // Delete clearBusy=false) so a second tap cannot re-enter mid-dismiss.
      clearLatch = false;
      Navigator.of(context).pop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!hostContext.mounted) {
          return;
        }
        unawaited(
          showCap19ActionsHalfSheet(hostContext, access: resolvedAccess),
        );
      });
    } finally {
      if (clearLatch) {
        _addToAlbumLatch = false;
        if (mounted) {
          setState(() {});
        }
      }
    }
  }

  Future<void> _onDelete() async {
    if (_deleteLatch || _addToAlbumLatch) {
      return;
    }
    _deleteLatch = true;
    // Close honesty bubble before latch UI; dismiss never pops the sheet.
    _dismissTimezoneNoteBubble();
    // Latch alone blocks dismiss during Cap 23 gate / Android confirm; busy
    // spinner only for Host.
    setState(() {});

    final hostContext = Cap24PanelHostContext.of(context);
    // Host outlives the sheet — use it when success lands after dismiss.
    final hostContainer = ProviderScope.containerOf(hostContext);
    var clearBusy = true;
    try {
      final result = await runCap24SoftDelete(
        context: context,
        ref: ref,
        onHostStarting: () {
          if (mounted) {
            setState(() => _hostBusy = true);
          }
        },
      );
      switch (result.outcome) {
        case Cap24SoftDeleteOutcome.success:
          final deletedId = result.assetId;
          if (deletedId != null && deletedId.isNotEmpty) {
            await _applySuccessQueueKick(hostContainer, deletedId);
          }
          // Cap A5.3: even if the sheet is already gone, the queue kick above
          // still ran; only skip closing the panel.
          if (!mounted) {
            clearBusy = false;
            return;
          }
          // Keep busy through pop so dismiss cannot race the kick.
          clearBusy = false;
          Navigator.of(context).pop();
        case Cap24SoftDeleteOutcome.failed:
          if (!mounted) {
            return;
          }
          final l10n = AppLocalizations.of(context)!;
          showCap24SoftDeleteFailedToast(hostContext, l10n);
        case Cap24SoftDeleteOutcome.operationCancelled:
        case Cap24SoftDeleteOutcome.dismissed:
          break;
      }
    } finally {
      _deleteLatch = false;
      if (clearBusy && mounted) {
        setState(() => _hostBusy = false);
      }
    }
  }

  /// Cap 24.4 / A5.3: Host already succeeded — remove [deletedId] and land.
  ///
  /// Uses the Browse [host] container so a dismissed sheet can still kick.
  Future<void> _applySuccessQueueKick(
    ProviderContainer host,
    String deletedId,
  ) async {
    final feedIndex = host.read(mainBrowseFeedIndexProvider);
    final currentId = host.read(mainBrowseCurrentAssetIdProvider);
    if (currentId == deletedId) {
      unawaited(host.read(playbackCoordinatorProvider).onLeaveCurrent());
    }

    final landed = host.read(browseSessionProvider.notifier).removeAssetAndLand(
          assetId: deletedId,
          feedIndex: feedIndex,
        );
    if (landed == null) {
      return;
    }

    host.read(browseL2ReadySessionProvider.notifier).evict(deletedId);
    host.read(mainBrowseFeedIndexProvider.notifier).setIndex(landed);
    // Cap 24.4 / ADR-042 D8: intentional unconditional settled=true — not a
    // TODO. Mid-list land keeps the same feedIndex so setIndex is a no-op and
    // no gesture ScrollEnd / settle event will fire. Do not "fix" this by
    // waiting for PageController settle; that needs a separate mid-list signal
    // first — deleting this line alone would strand trailing chrome.
    host.read(mainBrowseVerticalFeedSettledProvider.notifier).setSettled(true);
  }

  String _sizeValueText(
    AppLocalizations l10n,
    PresentationSizeEntry? entry,
  ) {
    if (entry == null || !entry.resolved) {
      return '';
    }
    if (entry.fileSizeBytes == null) {
      return l10n.cap24MoreSheetUnavailableValue;
    }
    return formatOverlayFileSize(
      l10n: l10n,
      fileSizeBytes: entry.fileSizeBytes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    final assetId = ref.watch(mainBrowseCurrentAssetIdProvider);
    final sizeEntry = assetId == null
        ? null
        : ref.watch(presentationSizeCacheProvider)[assetId];
    final titleStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: tokens.onMediaMuted,
        );
    final valueStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: tokens.onMedia,
        );
    // Match File size / Saved time value-line height to the text metrics only.
    final valueFontSize = valueStyle?.fontSize ?? 14;
    final valueHeightFactor = valueStyle?.height ?? 1.0;
    final valueLineHeight = valueFontSize * valueHeightFactor;
    // Cap 24 half-sheet Delete: outlined destructive (iOS systemRed via
    // tokens.destructive), not brand accent fill. Overturns the brief
    // "accept accent filled" draft. Cap 24 destructive #FF3B30 and Cap 22
    // accent delete-label text (#FC2555 Light) are two independent decisions —
    // coexistence is intentional until a future design-system pass; not a bug.
    // Cap 26.5 Add to Album: same OutlinedButton geometry as Delete; muted
    // chrome (onMediaMuted + onMedia×0.4 border) — not destructive / accent.
    final deleteButtonStyle = OutlinedButton.styleFrom(
      foregroundColor: tokens.destructive,
      disabledForegroundColor: tokens.destructive,
      side: BorderSide(color: tokens.destructive),
      minimumSize: const Size(double.infinity, 48),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    );
    final addToAlbumButtonStyle = OutlinedButton.styleFrom(
      foregroundColor: tokens.onMediaMuted,
      disabledForegroundColor: tokens.onMediaMuted,
      side: BorderSide(color: tokens.onMedia.withValues(alpha: 0.4)),
      minimumSize: const Size(double.infinity, 48),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
    );
    final showFilePath = ref.watch(presentationFilePathRepositoryProvider) != null;
    final wrapFileName = showFilePath;
    final isMove = ref.watch(androidMoveRepositoryProvider) != null;
    final isPermanentDelete =
        ref.watch(androidDeleteRepositoryProvider) != null;
    final heightFactor = showFilePath
        ? kCap24MoreHalfSheetMaxHeightFactorWithFilePath
        : kCap19ActionsHalfSheetMaxHeightFactor;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * heightFactor;
    final busy = _hostBusy;
    final latch = _deleteLatch || _addToAlbumLatch;

    // Cap 26.4: Overlay-equivalent size refresh when L2 becomes ready.
    ref.listen<bool>(mainBrowseCurrentAssetLayer2DisplayReadyProvider,
        (previous, next) {
      if (previous != true && next == true) {
        _requestSizeIfNeeded(refreshResolvedNil: true);
      }
    });

    return PopScope(
      canPop: !latch,
      child: KeyedSubtree(
        key: const Key('cap24MoreHalfSheet'),
        child: ConstrainedBox(
          key: const Key('cap24MoreHalfSheetHeightConstraint'),
          constraints: BoxConstraints(maxHeight: maxSheetHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: tokens.onMedia.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Cap 26.4: Location content deferred (debt 401); zero-height slot.
                const KeyedSubtree(
                  key: Key('cap24MoreSheetLocationSlot'),
                  child: SizedBox.shrink(),
                ),
                // Cap A5.1: File path between Location and File name (Android).
                if (showFilePath) ...[
                  _moreSheetMetaBlock(
                    blockKey: const Key('cap24MoreSheetFilePathBlock'),
                    titleKey: const Key('cap24MoreSheetFilePathTitle'),
                    title: l10n.cap24MoreSheetFilePathTitle,
                    titleStyle: titleStyle,
                    value: Text(
                      _filePathValueText(l10n),
                      key: const Key('cap24MoreSheetFilePathValue'),
                      style: valueStyle,
                    ),
                  ),
                  const SizedBox(height: kCap24MoreSheetMetaBlockGap),
                ],
                // Cap 37: File name between Location (or File path) and File size.
                _moreSheetMetaBlock(
                  blockKey: const Key('cap24MoreSheetFileNameBlock'),
                  titleKey: const Key('cap24MoreSheetFileNameTitle'),
                  title: l10n.cap37MoreSheetFileNameTitle,
                  titleStyle: titleStyle,
                  value: Text(
                    _fileNameValueText(l10n),
                    key: const Key('cap24MoreSheetFileNameValue'),
                    style: valueStyle,
                    maxLines: wrapFileName ? null : 1,
                    overflow: wrapFileName
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: kCap24MoreSheetMetaBlockGap),
                _moreSheetMetaBlock(
                  blockKey: const Key('cap24MoreSheetFileSizeBlock'),
                  titleKey: const Key('cap24MoreSheetFileSizeTitle'),
                  title: l10n.cap24MoreSheetFileSizeTitle,
                  titleStyle: titleStyle,
                  value: Text(
                    _sizeValueText(l10n, sizeEntry),
                    key: const Key('cap24MoreSheetFileSizeValue'),
                    style: valueStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: kCap24MoreSheetMetaBlockGap),
                if (_landmarkResolved && _landmark != null) ...[
                  _moreSheetMetaBlock(
                    blockKey: const Key('cap24MoreSheetSavedTimeBlock'),
                    titleKey: const Key('cap24MoreSheetSavedTimeTitle'),
                    title: l10n.cap24MoreSheetSavedTimeTitle,
                    titleStyle: titleStyle,
                    value: Row(
                      // Icon immediately after the time — not trailing-end.
                      // Keep value-line height = text line (same as File size);
                      // 44pt `i` hit overflows via OverflowBox so title→value
                      // optical gap stays kCap24MoreSheetTitleValueGap.
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          fit: FlexFit.loose,
                          child: Text(
                            _landmark!.displayText,
                            key: Key(
                              _landmark!.fromLibrary
                                  ? 'cap24SoftDeleteSheetMinuteLibrary'
                                  : 'cap24SoftDeleteSheetMinuteBare',
                            ),
                            style: valueStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: l10n
                              .cap24SoftDeleteSheetMinuteTimezoneInfoSemantics,
                          child: KeyedSubtree(
                            key: const Key(
                              'cap24SoftDeleteSheetMinuteTimezoneInfo',
                            ),
                            child: SizedBox(
                              width: kCap24MoreSheetTimezoneInfoLayoutWidth,
                              height: valueLineHeight,
                              child: OverflowBox(
                                minWidth: kCap24MoreSheetTimezoneInfoHit,
                                maxWidth: kCap24MoreSheetTimezoneInfoHit,
                                minHeight: kCap24MoreSheetTimezoneInfoHit,
                                maxHeight: kCap24MoreSheetTimezoneInfoHit,
                                alignment: Alignment.center,
                                child: IconButton(
                                  key: _timezoneInfoAnchorKey,
                                  icon: Icon(
                                    Icons.info_outline,
                                    size: 18,
                                    color: tokens.onMediaMuted,
                                  ),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints(
                                    minWidth: kCap24MoreSheetTimezoneInfoHit,
                                    minHeight: kCap24MoreSheetTimezoneInfoHit,
                                  ),
                                  onPressed:
                                      latch ? null : _toggleTimezoneNoteBubble,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: kCap24MoreSheetMetaBlockGap),
                ],
                OutlinedButton(
                  key: const Key('cap24MoreSheetAddToAlbum'),
                  onPressed: latch ? null : _onAddToAlbum,
                  style: addToAlbumButtonStyle,
                  child: Text(
                    isMove
                        ? l10n.capA5MoveToAlbumTitle
                        : l10n.cap19PanelAddToAlbumTitle,
                    // Same titleMedium size as Delete; w400 so the longer
                    // label does not read heavier than destructive Delete.
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: tokens.onMediaMuted,
                          fontWeight: FontWeight.w400,
                        ),
                  ),
                ),
                const SizedBox(height: kCap24MoreSheetMetaBlockGap),
                OutlinedButton(
                  key: const Key('cap24SoftDeleteSheetDelete'),
                  onPressed: latch ? null : _onDelete,
                  style: deleteButtonStyle,
                  child: busy
                      ? SizedBox(
                          key: const Key('cap24SoftDeleteSheetDeleteBusy'),
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: tokens.destructive,
                          ),
                        )
                      : Text(
                          isPermanentDelete
                              ? l10n.capA5DeletePermanently
                              : l10n.cap24SoftDeleteSheetDelete,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                color: tokens.destructive,
                              ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared title + value chrome so File size / Saved time use the same gap.
Widget _moreSheetMetaBlock({
  required Key blockKey,
  required Key titleKey,
  required String title,
  required TextStyle? titleStyle,
  required Widget value,
}) {
  return KeyedSubtree(
    key: blockKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          key: titleKey,
          style: titleStyle,
        ),
        const SizedBox(height: kCap24MoreSheetTitleValueGap),
        value,
      ],
    ),
  );
}
