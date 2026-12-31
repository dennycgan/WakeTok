import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/app/browse/browse_listen_session.dart';
import 'package:waketok/app/cap19_left_swipe_providers.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/features/main_browse/browse_first_launch_coach_icons.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/cap19_left_swipe_arbitration.dart';
import 'package:waketok/features/main_browse/cap19_left_swipe_session.dart';
import 'package:waketok/features/main_browse/cap30_first_launch_guide_wiring.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/l10n/app_localizations.dart';

/// Photo-App-A-class one-shot left-swipe coach mark (Cap 19.6).
const Duration kCap19LeftSwipeGuideDuration = Duration(milliseconds: 2500);

class Cap19LeftSwipeGuideHost extends ConsumerStatefulWidget {
  const Cap19LeftSwipeGuideHost({super.key});

  @override
  ConsumerState<Cap19LeftSwipeGuideHost> createState() =>
      _Cap19LeftSwipeGuideHostState();
}

class _Cap19LeftSwipeGuideHostState extends ConsumerState<Cap19LeftSwipeGuideHost> {
  bool _prefsLoaded = false;
  bool _leftSwipeAddEnabled = true;
  bool _leftSwipeGuideEnabled = true;
  bool _visible = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadPrefs);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = ref.read(cap19LeftSwipePreferencesProvider);
    final addEnabled = await prefs.isLeftSwipeAddEnabled();
    final guideEnabled = await prefs.isLeftSwipeGuideEnabled();
    if (!mounted) {
      return;
    }
    setState(() {
      _prefsLoaded = true;
      _leftSwipeAddEnabled = addEnabled;
      _leftSwipeGuideEnabled = guideEnabled;
    });
    _maybeShowGuide();
  }

  void _maybeShowGuide() {
    if (!_prefsLoaded || _visible) {
      return;
    }
    Future.microtask(_maybeShowGuideAsync);
  }

  Future<void> _maybeShowGuideAsync() async {
    if (!_prefsLoaded || _visible || !mounted) {
      return;
    }
    final destination = ref.read(mainBrowseDestinationProvider);
    final assetId = ref.read(mainBrowseCurrentAssetIdProvider);
    final browseReady =
        destination == MainBrowseDestination.browse &&
        assetId != null &&
        assetId.isNotEmpty;

    // Shared Cap 30 orchestrator: sync ready before D6 so arm and block
    // use the same instance as the `<1>` Host (ADR-060 / Cap 30.3).
    final orch = ref.read(cap30FirstLaunchGuideOrchestratorProvider);
    await syncCap30BrowseReady(
      orch: orch,
      bumpEpoch: () =>
          ref.read(cap30FirstLaunchGuideEpochProvider.notifier).bump(),
      ready: browseReady,
    );
    if (!mounted || _visible) {
      return;
    }
    if (orch.shouldBlockLeftSwipeGuide) {
      return;
    }
    // Cap 40.4a: do not show (or consume the launch slot) while Listen is on.
    if (ref.read(browseListenChromeDisabledProvider)) {
      return;
    }

    final shouldShow = effectiveLeftSwipeGuideVisible(
      leftSwipeAddEnabled: _leftSwipeAddEnabled,
      leftSwipeGuideEnabled: _leftSwipeGuideEnabled,
      sessionGuideAlreadyShown: Cap19LeftSwipeGuideSession.guideShownThisLaunch,
      browseItemReady: browseReady,
    );
    if (!shouldShow) {
      return;
    }
    Cap19LeftSwipeGuideSession.markGuideShown();
    setState(() => _visible = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(kCap19LeftSwipeGuideDuration, () {
      if (mounted) {
        setState(() => _visible = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(mainBrowseDestinationProvider, (_, __) => _maybeShowGuide());
    ref.listen(mainBrowseCurrentAssetIdProvider, (_, __) => _maybeShowGuide());
    ref.listen(cap19LeftSwipePrefsRevisionProvider, (_, __) {
      Future.microtask(_loadPrefs);
    });
    ref.listen(cap30FirstLaunchGuideEpochProvider, (_, __) {
      _maybeShowGuide();
    });
    ref.listen<bool>(browseListenChromeDisabledProvider, (previous, next) {
      if (next) {
        if (_visible) {
          setState(() => _visible = false);
        }
        return;
      }
      _maybeShowGuide();
    });

    if (!_visible) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    final titleStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
          color: tokens.onMedia,
          fontWeight: FontWeight.w600,
        );
    final subtitleStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: tokens.onMediaMuted,
        );

    return IgnorePointer(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: DecoratedBox(
            key: const Key('cap19LeftSwipeGuide'),
            decoration: BoxDecoration(
              color: browseCoachSheetFill(tokens),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  BrowseFirstLaunchCoachArrowIcon(
                    icon: CupertinoIcons.arrow_left,
                    color: tokens.onMedia,
                    shadows: tokens.onMediaLabelShadows,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.cap19LeftSwipeGuideTitle,
                    key: const Key('cap19LeftSwipeGuideTitle'),
                    textAlign: TextAlign.center,
                    style: titleStyle,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.cap19LeftSwipeGuideSubtitle,
                    key: const Key('cap19LeftSwipeGuideSubtitle'),
                    textAlign: TextAlign.center,
                    style: subtitleStyle,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
