import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/order_control_panel_open.dart';
import 'package:waketok/l10n/app_localizations.dart';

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
          child: const OrderControlHalfSheet(),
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

class OrderControlHalfSheet extends ConsumerStatefulWidget {
  const OrderControlHalfSheet({super.key});

  @override
  ConsumerState<OrderControlHalfSheet> createState() =>
      _OrderControlHalfSheetState();
}

class _OrderControlHalfSheetState extends ConsumerState<OrderControlHalfSheet> {
  late OrderPolicy _draft;

  /// Cap 38: a reset takes over from any Confirm still applying.
  bool _resetRequested = false;

  @override
  void initState() {
    super.initState();
    _draft = effectiveBrowseOrderPolicy(ref.read(browseOrderPreferenceProvider));
  }

  void _onReset() {
    if (_resetRequested) {
      return;
    }
    _resetRequested = true;
    // The reset uses the order selected here. An unchanged one is not written,
    // so a null preference stays null.
    if (_draft !=
        effectiveBrowseOrderPolicy(ref.read(browseOrderPreferenceProvider))) {
      ref.read(browseOrderPreferenceProvider.notifier).setPreference(_draft);
    }
    unawaited(startBrowseListReset(context));
    if (ModalRoute.isCurrentOf(context) ?? false) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _onConfirm() async {
    if (_resetRequested) {
      return;
    }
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
    if (ModalRoute.isCurrentOf(context) ?? false) {
      Navigator.of(context).pop();
    }
  }

  void _onCancel() {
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
              _titleRow(l10n: l10n, tokens: tokens, titleStyle: titleStyle),
              const SizedBox(height: 4),
              for (final policy in OrderPolicy.values)
                RadioListTile<OrderPolicy>(
                  key: Key('orderControlOption_${policy.name}'),
                  value: policy,
                  groupValue: _draft,
                  onChanged: (next) {
                    if (next == null) {
                      return;
                    }
                    setState(() => _draft = next);
                  },
                  activeColor: tokens.accent,
                  title: Text(
                    orderPolicySheetLabel(l10n, policy),
                    style: bodyStyle,
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('orderControlCancel'),
                      onPressed: _onCancel,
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
                      onPressed: () => unawaited(_onConfirm()),
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.accent,
                        foregroundColor: tokens.onAccent,
                      ),
                      child: Text(l10n.mainBrowseOrderSheetConfirm),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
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
              onPressed: _onReset,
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
