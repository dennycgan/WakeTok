import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_listen_session.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/main_browse/cap19_browse_toast.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/order_control_panel_open.dart';
import 'package:waketok/l10n/app_localizations.dart';

/// Cap 40.4b: toast when Videos ∩ pool is empty after enter.
const Key listenModeNoVideosToastKey = Key('listenModeNoVideosToast');

/// Cap 40.4b: toast when arm or enterListen fails.
const Key listenModeStartFailedToastKey = Key('listenModeStartFailedToast');

/// Bottom-bar short label for the effective order policy (ADR-055).
String orderPolicySlotLabel(AppLocalizations l10n, OrderPolicy policy) {
  return switch (policy) {
    OrderPolicy.newestFirst => l10n.mainBrowseOrderNewest,
    OrderPolicy.oldestFirst => l10n.mainBrowseOrderOldest,
    OrderPolicy.shuffle => l10n.mainBrowseOrderShuffle,
  };
}

/// Half-sheet option label (full wording; not abbreviated like the slot).
String orderPolicySheetLabel(AppLocalizations l10n, OrderPolicy policy) {
  return switch (policy) {
    OrderPolicy.newestFirst => l10n.mainBrowseOrderSheetNewest,
    OrderPolicy.oldestFirst => l10n.mainBrowseOrderSheetOldest,
    OrderPolicy.shuffle => l10n.mainBrowseOrderSheetShuffle,
  };
}

/// Effective process order (`preference ?? shuffle`) — ADR-055 / ADR-056 D6.
OrderPolicy effectiveBrowseOrderPolicy(OrderPolicy? preference) {
  return preference ?? OrderPolicy.shuffle;
}

/// Opens the Cap 27.4 order-control half-sheet (ADR-055 Layer 1 only).
///
/// Stricter than Cap 24 "…": [isDismissible] and [enableDrag] are both false.
/// Confirm / Cancel (and PopScope-blocked system back) are the only exits.
Future<void> showOrderControlHalfSheet(BuildContext context) {
  final darkTheme = waketokTheme(Brightness.dark);
  final tokens = darkTheme.extension<WakeTokTokens>()!;
  final hostContext = context;
  final panelOpen = ProviderScope.containerOf(context)
      .read(orderControlPanelOpenProvider.notifier);
  panelOpen.setOpen(true);

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    isDismissible: false,
    barrierColor: tokens.feedBackground.withValues(
      alpha: kCap19ActionsHalfSheetBarrierOpacity,
    ),
    backgroundColor: Colors.transparent,
    builder: (context) => Theme(
      data: darkTheme,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        child: ColoredBox(
          color: tokens.mediaSheetSurface.withValues(
            alpha: kCap19ActionsHalfSheetTintOpacity,
          ),
          child: OrderControlHalfSheet(hostContext: hostContext),
        ),
      ),
    ),
  ).whenComplete(() => panelOpen.setOpen(false));
}

/// Cap 38: starts a list reset and announces its progress to VoiceOver.
///
/// The reset takes effect synchronously, before this returns its future.
/// [context] may be disposed right after the call. Nothing is announced
/// outside Browse, for a superseded reset, or for an empty list (its own text
/// is read instead).
Future<void> startBrowseListReset(
  BuildContext context, {
  bool showWaitImmediately = false,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context)!;
  final view = View.of(context);
  final textDirection = Directionality.of(context);
  void announce(String message) {
    if (container.read(mainBrowseDestinationProvider) !=
            MainBrowseDestination.browse ||
        container.read(browseCoveringRouteOpenProvider)) {
      return;
    }
    unawaited(
      SemanticsService.sendAnnouncement(view, message, textDirection),
    );
  }

  final reset = container
      .read(browseListResetProvider.notifier)
      .start(showWaitImmediately: showWaitImmediately);
  announce(l10n.mainBrowseListResetInProgress);
  switch (await reset) {
    case BrowseListResetOutcome.completed:
    case BrowseListResetOutcome.completedNoVideos:
      final list = container.read(browseSessionProvider).asData?.value;
      if (list != null && list.orderedAssetIds.isNotEmpty) {
        announce(l10n.mainBrowseListResetDone);
      }
    case BrowseListResetOutcome.failed:
      announce(l10n.mainBrowseFeedResolveFailed);
    case BrowseListResetOutcome.superseded:
      break;
  }
}

/// Cap 40.4b: shared Listen enter used by Confirm, Reset, and Feed Retry.
///
/// Capture [hostContext] from Browse (not the sheet). The sheet may already
/// be closed when this awaits. Toasts are skipped outside Browse or when a
/// covering route is open.
Future<BrowseListenEnterResult> startBrowseListenEnter(
  BuildContext hostContext, {
  required bool repeatOne,
  required OrderPolicy order,
}) async {
  final container = ProviderScope.containerOf(hostContext, listen: false);
  final l10n = AppLocalizations.of(hostContext)!;
  final view = View.of(hostContext);
  final textDirection = Directionality.of(hostContext);

  void announce(String message) {
    if (container.read(mainBrowseDestinationProvider) !=
            MainBrowseDestination.browse ||
        container.read(browseCoveringRouteOpenProvider)) {
      return;
    }
    unawaited(
      SemanticsService.sendAnnouncement(view, message, textDirection),
    );
  }

  void maybeToast(String message, Key toastKey) {
    if (!hostContext.mounted) {
      return;
    }
    if (container.read(mainBrowseDestinationProvider) !=
            MainBrowseDestination.browse ||
        container.read(browseCoveringRouteOpenProvider)) {
      return;
    }
    showCap19BrowseToast(
      hostContext,
      message: message,
      toastKey: toastKey,
    );
  }

  final enter = container.read(browseListenSessionProvider.notifier).enter(
    repeatOne: repeatOne,
    order: order,
    fallbackTitle: l10n.listenModeFallbackTitle,
  );
  announce(l10n.mainBrowseListResetInProgress);
  final result = await enter;
  switch (result) {
    case BrowseListenEnterResult.entered:
    case BrowseListenEnterResult.noVideos:
      announce(l10n.mainBrowseListResetDone);
      if (result == BrowseListenEnterResult.noVideos) {
        maybeToast(l10n.listenModeNoVideosInList, listenModeNoVideosToastKey);
      }
    case BrowseListenEnterResult.readFailed:
      announce(l10n.mainBrowseFeedResolveFailed);
    case BrowseListenEnterResult.armFailed:
    case BrowseListenEnterResult.enterFailed:
      maybeToast(l10n.listenModeStartFailed, listenModeStartFailedToastKey);
    case BrowseListenEnterResult.emptyPool:
    case BrowseListenEnterResult.cancelled:
    case BrowseListenEnterResult.unsupported:
    case BrowseListenEnterResult.superseded:
      break;
  }
  return result;
}

class OrderControlHalfSheet extends ConsumerStatefulWidget {
  const OrderControlHalfSheet({super.key, this.hostContext});

  /// Browse context under the modal — used after the sheet pops.
  /// Falls back to this widget's context in unit pumps that omit it.
  final BuildContext? hostContext;

  @override
  ConsumerState<OrderControlHalfSheet> createState() =>
      _OrderControlHalfSheetState();
}

class _OrderControlHalfSheetState extends ConsumerState<OrderControlHalfSheet> {
  late OrderPolicy _draft;

  /// Cap 38: a reset takes over from any Confirm still applying.
  bool _resetRequested = false;

  /// Cap 40.4b: blocks double Confirm / Reset / Exit.
  bool _busy = false;

  /// Draft Listen switch (only meaningful while phase is off).
  bool _listenDraftOn = false;

  /// Draft repeat-one; each sheet open defaults to auto-advance (false).
  bool _repeatOneDraft = false;

  /// null = still loading / unknown / resolve failed — switch stays enabled.
  /// true = Videos ∩ pool confirmed empty.
  bool? _videosIntersectEmpty;

  int _videosProbeGen = 0;

  /// Last Listen phase observed while this sheet was open (external-end UI).
  late BrowseListenPhase _seenListenPhase;

  @override
  void initState() {
    super.initState();
    _draft = effectiveBrowseOrderPolicy(ref.read(browseOrderPreferenceProvider));
    final listen = ref.read(browseListenSessionProvider);
    _seenListenPhase = listen.phase;
    if (listen.phase != BrowseListenPhase.off) {
      _repeatOneDraft = listen.repeatOne;
    } else {
      _repeatOneDraft = false;
    }
    if (ref.read(platformCapabilitiesProvider).supportsListenMode &&
        listen.phase == BrowseListenPhase.off) {
      unawaited(_probeVideosIntersect());
    }
  }

  Future<void> _probeVideosIntersect() async {
    final gen = ++_videosProbeGen;
    final asyncSession = ref.read(browseSessionProvider);
    // Loading or failed session → unknown (keep switch enabled). Do not
    // treat a missing or stale list as an empty pool.
    final sessionData = asyncSession.asData?.value;
    if (sessionData == null || asyncSession.hasError) {
      if (!mounted || gen != _videosProbeGen) {
        return;
      }
      setState(() => _videosIntersectEmpty = null);
      return;
    }
    final pool = sessionData.orderedAssetIds;
    try {
      final resolved = await ref
          .read(assetSourceRepositoryProvider)
          .resolve(SourceReference.videos);
      if (!mounted || gen != _videosProbeGen) {
        return;
      }
      final videoIds = resolved.assetIdentifiers.toSet();
      final empty = pool.every((id) => !videoIds.contains(id));
      setState(() {
        _videosIntersectEmpty = empty;
        if (empty) {
          _listenDraftOn = false;
          _repeatOneDraft = false;
        }
      });
    } catch (_) {
      if (!mounted || gen != _videosProbeGen) {
        return;
      }
      // Keep switch enabled (unknown).
      setState(() => _videosIntersectEmpty = null);
    }
  }

  void _popIfCurrent() {
    if (ModalRoute.isCurrentOf(context) ?? false) {
      Navigator.of(context).pop();
    }
  }

  void _onReset() {
    // Cap 38: Reset may interrupt an in-flight Confirm — do not gate on _busy.
    if (_resetRequested) {
      return;
    }
    _resetRequested = true;
    _busy = true;
    final supportsListen =
        ref.read(platformCapabilitiesProvider).supportsListenMode;
    final phase = ref.read(browseListenSessionProvider).phase;
    final listening = supportsListen && phase != BrowseListenPhase.off;
    final enterListen = supportsListen && (_listenDraftOn || listening);

    final host = widget.hostContext ?? context;
    _popIfCurrent();
    if (enterListen) {
      // Listen enter writes the draft order only after arm succeeds (§8.1).
      unawaited(
        startBrowseListenEnter(
          host,
          repeatOne: _repeatOneDraft,
          order: _draft,
        ),
      );
    } else {
      // The reset uses the order selected here. An unchanged one is not written,
      // so a null preference stays null.
      if (_draft !=
          effectiveBrowseOrderPolicy(ref.read(browseOrderPreferenceProvider))) {
        ref.read(browseOrderPreferenceProvider.notifier).setPreference(_draft);
      }
      unawaited(startBrowseListReset(host));
    }
  }

  Future<void> _onConfirm() async {
    if (_resetRequested || _busy) {
      return;
    }

    final supportsListen =
        ref.read(platformCapabilitiesProvider).supportsListenMode;
    final listen = ref.read(browseListenSessionProvider);
    final phase = listen.phase;
    final listening = supportsListen && phase != BrowseListenPhase.off;
    final host = widget.hostContext ?? context;
    final effectiveOrder = effectiveBrowseOrderPolicy(
      ref.read(browseOrderPreferenceProvider),
    );
    final orderChanged = _draft != effectiveOrder;
    final midListenReadFailure = listening &&
        phase == BrowseListenPhase.awaitingPlan &&
        listen.lastFailure?.kind == BrowseListenFailureKind.enterRead;

    if (!supportsListen || (!_listenDraftOn && !listening)) {
      // Cap 27.4 / Cap 38 Confirm — no Listen changes. Do not set _busy so
      // Reset can interrupt during the await (Cap 38 G).
      final applied = await ref
          .read(browseSessionProvider.notifier)
          .applyConfirmedOrderPreference(_draft);
      if (!mounted || _resetRequested) {
        return;
      }
      if (applied) {
        // New head at index 0 — reset current-item chrome only (not session L2).
        ref.read(mainBrowseFeedIndexProvider.notifier).setIndex(0);
        ref.read(mainBrowseVerticalFeedSettledProvider.notifier).setSettled(true);
        ref
            .read(mainBrowseCurrentAssetHostUnavailableProvider.notifier)
            .setUnavailable(false);
        ref
            .read(mainBrowseCurrentAssetLayer2DisplayReadyProvider.notifier)
            .setReady(false);
        ref
            .read(mainBrowseCurrentLiveMotionMountedProvider.notifier)
            .setMounted(false);
        ref
            .read(mainBrowseCurrentAssetListAvailabilityProvider.notifier)
            .setAvailability(null);
      }
      // A sheet closed during the await stays mounted through its exit
      // animation; popping then would remove the page beneath it.
      _popIfCurrent();
      return;
    }

    _busy = true;

    if (!listening && _listenDraftOn) {
      // Off + switch on → enter (any order draft).
      _popIfCurrent();
      unawaited(
        startBrowseListenEnter(
          host,
          repeatOne: _repeatOneDraft,
          order: _draft,
        ),
      );
      return;
    }

    // Listening (including mid-Listen read-failure UI).
    if (midListenReadFailure) {
      if (orderChanged || _repeatOneDraft != listen.repeatOne) {
        _popIfCurrent();
        unawaited(
          startBrowseListenEnter(
            host,
            repeatOne: _repeatOneDraft,
            order: _draft,
          ),
        );
      } else {
        _popIfCurrent();
      }
      return;
    }

    if (orderChanged) {
      _popIfCurrent();
      unawaited(
        startBrowseListenEnter(
          host,
          repeatOne: _repeatOneDraft,
          order: _draft,
        ),
      );
      return;
    }

    if (_repeatOneDraft != listen.repeatOne) {
      final ok = await ref
          .read(browseListenSessionProvider.notifier)
          .setRepeatOne(_repeatOneDraft);
      if (!mounted || _resetRequested) {
        return;
      }
      if (!ok) {
        // Keep displayed draft matching session (Swift / fail → unchanged).
        setState(() => _repeatOneDraft = listen.repeatOne);
        _busy = false;
        return;
      }
      _popIfCurrent();
      return;
    }

    _popIfCurrent();
  }

  void _onExit() {
    if (_busy || _resetRequested) {
      return;
    }
    final notifier = ref.read(browseListenSessionProvider.notifier);
    if (notifier.isArmingOrReading) {
      return;
    }
    _busy = true;
    _popIfCurrent();
    unawaited(
      ref.read(browseListenSessionProvider.notifier).exit(
            mode: ListenExitMode.continueAndHandoff,
          ),
    );
  }

  void _onCancel() {
    if (_busy) {
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    final titleStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
          color: tokens.onMedia,
        );
    final bodyStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: tokens.onMedia,
        );

    final hasSystemBack = ref.watch(platformCapabilitiesProvider).hasSystemBack;
    final supportsListen =
        ref.watch(platformCapabilitiesProvider).supportsListenMode;
    final listen = ref.watch(browseListenSessionProvider);
    final listening = supportsListen && listen.phase != BrowseListenPhase.off;
    final exitDisabled = listening &&
        ref.read(browseListenSessionProvider.notifier).isArmingOrReading;

    // When Listen ends under an open sheet, show the off UI and re-probe.
    if (_seenListenPhase != BrowseListenPhase.off &&
        listen.phase == BrowseListenPhase.off) {
      _seenListenPhase = BrowseListenPhase.off;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        setState(() {
          _listenDraftOn = false;
          _repeatOneDraft = false;
          _videosIntersectEmpty = null;
        });
        if (ref.read(platformCapabilitiesProvider).supportsListenMode) {
          unawaited(_probeVideosIntersect());
        }
      });
    } else {
      _seenListenPhase = listen.phase;
    }

    final orderRadios = RadioGroup<OrderPolicy>(
      groupValue: _draft,
      onChanged: (next) {
        if (_busy || next == null) {
          return;
        }
        setState(() => _draft = next);
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final policy in OrderPolicy.values)
            RadioListTile<OrderPolicy>(
              key: Key('orderControlOption_${policy.name}'),
              value: policy,
              activeColor: tokens.accent,
              title: Text(
                orderPolicySheetLabel(l10n, policy),
                style: bodyStyle,
              ),
            ),
        ],
      ),
    );

    final listenBody = <Widget>[
      if (!listening) ...[
        SwitchListTile(
          key: const Key('orderControlListenSwitch'),
          value: _listenDraftOn,
          onChanged: _busy || _videosIntersectEmpty == true
              ? null
              : (next) {
                  setState(() {
                    _listenDraftOn = next;
                    if (next) {
                      // Each open defaults auto-advance;
                      // turning on also resets to auto-advance.
                      _repeatOneDraft = false;
                    }
                  });
                },
          activeThumbColor: tokens.accent,
          title: Text(
            l10n.listenModeSwitch,
            style: bodyStyle,
          ),
        ),
        if (_videosIntersectEmpty == true)
          Padding(
            padding: const EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: 8,
            ),
            child: Text(
              l10n.listenModeNoVideosInList,
              key: const Key('orderControlListenNoVideos'),
              style: bodyStyle?.copyWith(
                color: tokens.onMedia.withValues(alpha: 0.7),
              ),
            ),
          ),
      ],
      if (listening || _listenDraftOn)
        RadioGroup<bool>(
          groupValue: _repeatOneDraft,
          onChanged: (next) {
            if (_busy || next == null) {
              return;
            }
            setState(() => _repeatOneDraft = next);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RadioListTile<bool>(
                key: const Key('orderControlListenRepeatOne'),
                value: true,
                activeColor: tokens.accent,
                title: Text(
                  l10n.listenModeRepeatOne,
                  style: bodyStyle,
                ),
              ),
              RadioListTile<bool>(
                key: const Key('orderControlListenAutoAdvance'),
                value: false,
                activeColor: tokens.accent,
                title: Text(
                  l10n.listenModeAutoAdvance,
                  style: bodyStyle,
                ),
              ),
            ],
          ),
        ),
    ];

    final actionButtons = Row(
      children: [
        Expanded(
          child: OutlinedButton(
            key: const Key('orderControlCancel'),
            onPressed: _busy ? null : _onCancel,
            style: OutlinedButton.styleFrom(
              foregroundColor: tokens.onMedia,
              side: BorderSide(
                color: tokens.onMedia.withValues(alpha: 0.4),
              ),
            ),
            child: Text(l10n.mainBrowseOrderSheetCancel),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            key: const Key('orderControlConfirm'),
            onPressed: _busy ? null : () => unawaited(_onConfirm()),
            style: FilledButton.styleFrom(
              backgroundColor: tokens.accent,
              foregroundColor: tokens.onAccent,
            ),
            child: Text(l10n.mainBrowseOrderSheetConfirm),
          ),
        ),
      ],
    );

    final handle = Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: tokens.onMedia.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );

    // Android / no Listen: keep the Cap 27.4 / Cap 38 single-scroll layout so
    // height and control positions stay identical to HEAD.
    final Widget sheetBody;
    if (!supportsListen) {
      sheetBody = SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            handle,
            _titleRow(l10n: l10n, tokens: tokens, titleStyle: titleStyle),
            const SizedBox(height: 4),
            orderRadios,
            const SizedBox(height: 8),
            actionButtons,
          ],
        ),
      );
    } else {
      // Listen: scrollable body + pinned footer. Modal max-height constrains
      // the Column; Flexible(loose) shrinks the body when space is tight.
      sheetBody = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            fit: FlexFit.loose,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  handle,
                  _titleRow(
                    l10n: l10n,
                    tokens: tokens,
                    titleStyle: titleStyle,
                  ),
                  const SizedBox(height: 4),
                  orderRadios,
                  ...listenBody,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                actionButtons,
                if (listening) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    key: const Key('orderControlListenExit'),
                    onPressed: (_busy || exitDisabled) ? null : _onExit,
                    style: TextButton.styleFrom(
                      foregroundColor: tokens.onMedia,
                      minimumSize: const Size(44, 44),
                    ),
                    child: Text(l10n.listenModeExit),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (hasSystemBack &&
            !didPop &&
            (ModalRoute.isCurrentOf(context) ?? false)) {
          _onCancel();
        }
      },
      child: KeyedSubtree(
        key: const Key('orderControlHalfSheet'),
        child: sheetBody,
      ),
    );
  }

  /// Title and the Cap 38 reset button. The title gives way first; the cap on
  /// the button only matters on narrow screens with enlarged text.
  Widget _titleRow({
    required AppLocalizations l10n,
    required WakeTokTokens tokens,
    required TextStyle? titleStyle,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: Text(
              l10n.mainBrowseOrderSheetTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: titleStyle,
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.65),
            child: TextButton.icon(
              key: const Key('orderControlReset'),
              onPressed: (_busy || _resetRequested) ? null : _onReset,
              style: TextButton.styleFrom(
                foregroundColor: tokens.onMedia,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
              ),
              icon: Icon(Icons.refresh, size: 18, color: tokens.onMedia),
              label: Text(
                l10n.mainBrowseOrderSheetReset,
                semanticsLabel: l10n.mainBrowseOrderSheetResetSemantics,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tokens.labelOnMedia.copyWith(color: tokens.onMedia),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
