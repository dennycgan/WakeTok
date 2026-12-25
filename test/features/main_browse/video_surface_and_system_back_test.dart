import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/android_video_surface.dart';
import 'package:waketok/app/browse/browse_session_providers.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/app/video_surface_providers.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/domain/playback/playback_models.dart';
import 'package:waketok/domain/playback/video_surface.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/vertical_media_feed.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_media_display_repository.dart';
import '../../library_smoke/fake_playback_repository.dart';
import '../authorization/permission_ui_test_harness.dart';
import 'still_cover_test_helpers.dart';

Finder _key(String value) => find.byKey(Key(value));

Future<ProviderContainer> _pumpShell(
  WidgetTester tester, {
  List<String> ids = const ['video'],
  PlatformCapabilities capabilities = PlatformCapabilities.ios,
  VideoSurfaceBuilder? builder,
  Stream<String>? stops,
  FakePlaybackRepository? playback,
  Completer<void>? confirming,
  bool video = true,
}) async {
  final display = FakeMediaDisplayRepository();
  for (final id in ids) {
    if (video) {
      display.displayErrorById[id] = 'unsupportedMedia';
      display.previewsById[id] = DisplayAsset(
        assetIdentifier: id,
        mediaKind: PlaybackMediaKind.video,
        localFilePath: writeStillCoverTestPng(id),
        pixelWidth: 320,
        pixelHeight: 180,
      );
    }
  }
  final harness =
      permissionUiHarness(
            repo: ControllablePhotosAuthorizationRepository(PhotosAccess.full),
            disableBrowseAllPrefetch: true,
            assetSources: FakeAssetSourceRepository(
              allIds: ids,
              availabilityById: FakeAssetSourceRepository.deviceLocalForIds(
                ids,
              ),
            ),
            mediaDisplay: display,
            playback: playback,
          )
          as ProviderScope;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...harness.overrides,
        platformCapabilitiesProvider.overrideWithValue(capabilities),
        if (builder != null)
          videoSurfaceBuilderProvider.overrideWithValue(builder),
        if (stops != null) playbackSystemStopsProvider.overrideWithValue(stops),
        if (confirming != null)
          browseSessionProvider.overrideWith(
            () => _PendingConfirmation(confirming),
          ),
      ],
      child: harness.child,
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(VerticalMediaFeed)),
  );
}

class _PendingConfirmation extends BrowseSessionNotifier {
  _PendingConfirmation(this.gate);
  final Completer<void> gate;

  @override
  Future<bool> applyConfirmedOrderPreference(OrderPolicy confirmed) async {
    await gate.future;
    return super.applyConfirmedOrderPreference(confirmed);
  }
}

void main() {
  testWidgets(
    'without injection the video slot retains its original subtree',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform_views,
        (call) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );
      final container = await _pumpShell(tester);
      expect(container.read(videoSurfaceBuilderProvider), isNull);
      final slot = tester.widget<KeyedSubtree>(
        _key('mainBrowseFeedVideo_video'),
      );
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final view = ((slot.child as IgnorePointer).child as UiKitView);
        expect(view.viewType, MediaFeedPage.playbackViewType);
        expect(view.creationParams, 'video');
        expect(view.creationParamsCodec, isA<StandardMessageCodec>());
        expect(view.gestureRecognizers, isEmpty);
      } else {
        expect(slot.child, isA<SizedBox>());
        expect((slot.child as SizedBox).width, double.infinity);
        expect((slot.child as SizedBox).height, double.infinity);
      }
      expect(await container.read(playbackSystemStopsProvider).isEmpty, isTrue);
      expect(_key('mainBrowseCenterPlayAffordance'), findsNothing);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets(
    'texture updates stay within the video slot and a system pause takes one tap to resume',
    (tester) async {
      final surface = ValueNotifier<VideoSurface?>(null);
      final zoom = ValueNotifier<VideoMagnification>((
        scale: 1,
        translationX: 0,
        translationY: 0,
      ));
      final stops = StreamController<String>.broadcast();
      addTearDown(stops.close);
      final playback = FakePlaybackRepository();
      var builds = 0;
      await _pumpShell(
        tester,
        playback: playback,
        stops: stops.stream,
        builder: (id) {
          builds++;
          return AndroidVideoSurface(
            assetIdentifier: id,
            surface: surface,
            magnification: zoom,
          );
        },
      );
      final slot = tester.widget<KeyedSubtree>(
        _key('mainBrowseFeedVideo_video'),
      );
      expect((slot.child as IgnorePointer).child, isA<AndroidVideoSurface>());
      final page = mediaFeedPageState(tester, 'video');
      final before = builds;
      surface.value = const VideoSurface(
        assetIdentifier: 'video',
        textureId: 17,
        width: 320,
        height: 180,
        pixelWidthHeightRatio: 1,
        rotationDegrees: 0,
      );
      await tester.pump();
      expect(
        tester.getRect(find.byType(Texture)),
        tester.getRect(_key('stillMagnificationContentBox')),
      );
      zoom.value = (scale: 2, translationX: 10, translationY: 20);
      await tester.pump();
      expect(tester.widget<Texture>(find.byType(Texture)).textureId, 17);
      expect(mediaFeedPageState(tester, 'video'), same(page));
      expect(builds, before);

      playback.calls.clear();
      stops.add('previous');
      await tester.pumpAndSettle();
      expect(playback.calls, isNot(contains('pause')));
      expect(_key('mainBrowseCenterPlayAffordance'), findsNothing);
      stops.add('video');
      await tester.pumpAndSettle();
      expect(playback.calls, contains('pause'));
      expect(_key('mainBrowseCenterPlayAffordance'), findsOneWidget);
      playback.calls.clear();
      await tester.tap(_key('mainBrowsePlaybackTapTarget'));
      await tester.pumpAndSettle();
      expect(playback.calls, contains('play'));
      expect(_key('mainBrowseCenterPlayAffordance'), findsNothing);
    },
  );

  for (final hasBack in [false, true]) {
    testWidgets(
      'Settings and order sheet handle popRoute with hasSystemBack=$hasBack',
      (tester) async {
        final container = await _pumpShell(
          tester,
          ids: ['one', 'two'],
          capabilities: hasBack
              ? PlatformCapabilities.android
              : PlatformCapabilities.ios,
        );
        final feed = tester.state(find.byType(VerticalMediaFeed));
        await tester.drag(find.byType(PageView), const Offset(0, -450));
        await tester.pumpAndSettle();
        expect(container.read(mainBrowseFeedIndexProvider), 1);
        await tester.tap(_key('mainBrowseNavSettingsSlot'));
        await tester.pumpAndSettle();
        await tester.tap(_key('mainBrowseOrderActionSlot'));
        await tester.pumpAndSettle();
        await tester.tap(_key('orderControlOption_newestFirst'));
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          _key('orderControlHalfSheet'),
          hasBack ? findsNothing : findsOneWidget,
        );
        expect(container.read(browseOrderPreferenceProvider), isNull);
        expect(
          container.read(mainBrowseDestinationProvider),
          MainBrowseDestination.settings,
        );
        if (!hasBack) {
          await tester.tap(_key('orderControlCancel'));
          await tester.pumpAndSettle();
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          container.read(mainBrowseDestinationProvider),
          hasBack
              ? MainBrowseDestination.browse
              : MainBrowseDestination.settings,
        );
        if (hasBack) {
          expect(tester.state(find.byType(VerticalMediaFeed)), same(feed));
          expect(container.read(mainBrowseFeedIndexProvider), 1);
          expect(
            tester.widget<PageView>(find.byType(PageView)).controller!.page,
            1,
          );
          expect(
            await Navigator.of(
              tester.element(find.byType(VerticalMediaFeed)),
            ).maybePop(),
            isFalse,
          );
        }
      },
    );
  }

  testWidgets('Back during confirmation closes only the order sheet', (
    tester,
  ) async {
    final gate = Completer<void>();
    final container = await _pumpShell(
      tester,
      capabilities: PlatformCapabilities.android,
      confirming: gate,
    );
    await tester.tap(_key('mainBrowseNavSettingsSlot'));
    await tester.pumpAndSettle();
    await tester.tap(_key('mainBrowseOrderActionSlot'));
    await tester.pumpAndSettle();
    await tester.tap(_key('orderControlConfirm'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(_key('orderControlHalfSheet'), findsNothing);
    expect(
      container.read(mainBrowseDestinationProvider),
      MainBrowseDestination.settings,
    );
    expect(_key('mainBrowseNavSettingsSlot'), findsOneWidget);
  });

  testWidgets(
    'Back dismisses the More sheet and a pushed route before the shell handles it',
    (tester) async {
      final container = await _pumpShell(
        tester,
        capabilities: PlatformCapabilities.android,
        video: false,
      );
      await ensureShellMediaCoverVisible(tester);
      await tester.tap(_key('cap24MoreEntryIcon'));
      await tester.pumpAndSettle();
      expect(_key('cap24MoreHalfSheet'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_key('cap24MoreHalfSheet'), findsNothing);
      expect(
        container.read(mainBrowseDestinationProvider),
        MainBrowseDestination.browse,
      );

      await tester.tap(_key('mainBrowseNavSettingsSlot'));
      await tester.pumpAndSettle();
      final context = tester.element(_key('mainBrowseNavSettingsSlot'));
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => const Scaffold(key: Key('detail'))),
        ),
      );
      await tester.pumpAndSettle();
      expect(_key('detail'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_key('detail'), findsNothing);
      expect(
        container.read(mainBrowseDestinationProvider),
        MainBrowseDestination.settings,
      );
    },
  );
}
