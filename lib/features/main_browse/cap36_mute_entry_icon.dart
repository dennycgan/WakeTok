import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_listen_session.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/shared_mute_provider.dart';
import 'package:waketok/l10n/app_localizations.dart';
import 'package:waketok/features/main_browse/center_playback_affordance.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/media_chrome_layout.dart';
import 'package:waketok/features/main_browse/pv_transition_guard.dart';

/// Cap 36: horizontal shift of the whole Mute button, in logical pixels.
///
/// Positive values move the button to the right. The icon, the 48pt hit area
/// and the tap ripple move together, so they stay concentric. The vertical
/// position at index 3 stays unchanged.
const double kCap36MuteButtonShiftX = 1.5;

/// Cap 36: size of the Mute glyph, in logical pixels.
///
/// Separate from [kActionColumnIconSize] so the Mute icon can be sized on its
/// own.
const double kCap36MuteIconSize = 36;

/// Cap 36: Action Column Mute toggle at index 3, above the album icon.
///
/// Global switch: shown on photos, videos and Live, and never dimmed or
/// disabled by actionable, cover or Layer 2 state. Hidden with the column
/// while the feed is unsettled or under PV transition cover (ADR-042 D8).
/// Cap 38: a running list reset is the only state that dims and disables it.
class Cap36MuteEntryIcon extends ConsumerWidget {
  const Cap36MuteEntryIcon({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settled = ref.watch(mainBrowseVerticalFeedSettledProvider);
    final assetId = ref.watch(mainBrowseCurrentAssetIdProvider);
    final covering =
        assetId != null &&
        assetId.isNotEmpty &&
        ref.watch(pvTransitionGuardProvider).isCovering(assetId);
    if (!settled || covering) {
      return const SizedBox.shrink();
    }

    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    final muted = ref.watch(sharedMuteProvider);
    final l10n = AppLocalizations.of(context)!;
    // Cap 38 list reset + Cap 40.4a Listen phase ≠ off.
    final listResetting = ref.watch(
      browseListResetProvider.select((s) => s.active),
    );
    final listenChromeDisabled = ref.watch(browseListenChromeDisabledProvider);
    final blocked = listResetting || listenChromeDisabled;

    final button = Semantics(
      button: true,
      enabled: !blocked,
      toggled: muted,
      label: l10n.cap36MuteEntryIconSemantics,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const Key('cap36MuteEntryIcon'),
          onTap: blocked
              ? null
              : () => ref.read(sharedMuteProvider.notifier).toggle(),
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: kActionColumnHitSize,
            height: kActionColumnHitSize,
            child: Center(
              child: Icon(
                muted
                    ? CupertinoIcons.speaker_slash
                    : CupertinoIcons.speaker_1,
                size: kCap36MuteIconSize,
                color: tokens.onMedia,
                shadows: tokens.onMediaLabelShadows,
              ),
            ),
          ),
        ),
      ),
    );
    return blocked
        ? Opacity(
            opacity: kActionColumnEntryIconDisabledOpacity,
            child: button,
          )
        : button;
  }
}

/// Positions [Cap36MuteEntryIcon] at action-column index 3.
class Cap36MuteEntryIconSlot extends StatelessWidget {
  const Cap36MuteEntryIconSlot({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    return Positioned(
      right: kMediaChromeTrailingInset - kCap36MuteButtonShiftX,
      bottom: actionColumnBottomInsetForIndex(
        3,
        mainBrowseActionColumnLowestBottomInset(tokens),
      ),
      child: const Cap36MuteEntryIcon(),
    );
  }
}
