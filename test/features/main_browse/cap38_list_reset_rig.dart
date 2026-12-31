import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/core/errors/app_error.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/playback_coordinator_provider.dart';
import 'package:waketok/features/main_browse/vertical_media_feed.dart';

import '../../library_smoke/fake_asset_share_repository.dart';
import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_live_photo_repository.dart';
import '../../library_smoke/fake_media_display_repository.dart';
import '../../library_smoke/fake_playback_repository.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

/// Browse shell on fakes, shared by the Cap 38 Feed tests.
const listResetVideos = ['v1', 'v2', 'v3'];

final currentFeedPage = find.byWidgetPredicate(
  (w) => w is MediaFeedPage && w.isCurrent,
);

class ListResetRig {
  ListResetRig(this.tester);

  final WidgetTester tester;
  final playback = FakePlaybackRepository();
  final live = FakeLivePhotoRepository(autoReady: true);
  final display = FakeMediaDisplayRepository();
  final share = FakeAssetShareRepository();
  late final FakeAssetSourceRepository sources;
  late final ProviderContainer container;
  final holds = <int, Completer<void>>{};
  bool failReads = false;

  /// Settled on the first item of [ids] in newest order.
  Future<void> pump({
    List<String> ids = listResetVideos,
    List<String> photosIds = const ['p1', 'p2'],
    Set<String> liveIds = const {},
    Set<String> photoIds = const {},
    Locale? locale,
  }) async {
    final videoIds = [
      for (final id in [...ids, ...photosIds])
        if (!liveIds.contains(id) && !photoIds.contains(id)) id,
    ];
    seedDecodableStillPaths(
      display,
      videoIds,
      mediaKind: PlaybackMediaKind.video,
    );
    for (final id in videoIds) {
      display.displaysById.remove(id);
      display.displayErrorById[id] = 'unsupportedMedia';
    }
    seedDecodableStillPaths(
      display,
      liveIds,
      mediaKind: PlaybackMediaKind.livePhoto,
    );
    seedDecodableStillPaths(display, photoIds);
    sources = FakeAssetSourceRepository(
      allIds: ids,
      photosIds: photosIds,
      availabilityById: FakeAssetSourceRepository.deviceLocalForIds([
        ...ids,
        ...photosIds,
      ]),
    );
    sources.beforeEachResolve = (call) async {
      await holds[call]?.future;
      if (failReads) {
        throw PlatformException(code: AppError.unknown.name);
      }
    };
    await tester.pumpWidget(
      permissionUiHarness(
        locale: locale,
        disableBrowseAllPrefetch: true,
        repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
        assetSources: sources,
        mediaDisplay: display,
        playback: playback,
        livePhoto: live,
        assetShare: share,
        // Cap 38 closed before Listen. Keep iOS chrome but leave Listen off so
        // Order-sheet Videos probes do not inflate resolve-call contracts.
        platformCapabilities: const PlatformCapabilities(
          followsSystemLocale: true,
          settingsRequiresAppPermissionsStep: false,
          accessScopeMayChangeWhileRunning: false,
          hasLeftSwipeAddToAlbum: true,
          accessStatusMayLagOnResume: true,
        ),
      ),
    );
    await work();
    container = ProviderScope.containerOf(
      tester.element(find.byType(VerticalMediaFeed)),
    );
    await container
        .read(browseSessionProvider.notifier)
        .applyConfirmedOrderPreference(OrderPolicy.newestFirst);
    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(0);
    await work();
    playback.calls.clear();
    playback.intentCalls.clear();
  }

  /// [frames] × 20 ms. The waiting state replaces the old page at 300 ms.
  Future<void> work([int frames = 15]) async {
    await tester.pump();
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Until the still [id] is painted and its action icons are usable.
  Future<void> settleStill(String id) async {
    await pumpUntilStillCoverReadyForAsset(tester, id);
    await work();
  }

  VerticalMediaFeedState get feed =>
      tester.state<VerticalMediaFeedState>(find.byType(VerticalMediaFeed));
  MediaFeedPage get page => tester.widget<MediaFeedPage>(currentFeedPage);
  MediaFeedPageState get pageState =>
      tester.state<MediaFeedPageState>(currentFeedPage);
  BrowseListResetNotifier get reset =>
      container.read(browseListResetProvider.notifier);
  bool get held => container.read(playbackCoordinatorProvider).isListResetHeld;
  int get plays => playback.calls
      .where((c) => c == 'play' || c == 'playFromCurrentPosition')
      .length;

  Completer<void> holdNextRead() =>
      holds[sources.resolveCalls] = Completer<void>();

  void go(MainBrowseDestination destination) => container
      .read(mainBrowseDestinationProvider.notifier)
      .select(destination);

  void selectSource(SourceReference source) =>
      container.read(browseChromeStateProvider.notifier).selectBuiltIn(source);

  Future<void> swipe(double dy) async {
    await tester.fling(find.byType(PageView), Offset(0, dy), 1500);
    await work();
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }
}
