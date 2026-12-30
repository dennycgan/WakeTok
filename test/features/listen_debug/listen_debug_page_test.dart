import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/listen/unsupported_listen_repository.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';
import 'package:waketok/features/listen_debug/listen_debug_page.dart';
import 'package:waketok/features/listen_debug/listen_providers.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_media_display_repository.dart';
import '../../library_smoke/fake_presentation_metadata_repository.dart';

ListenState _playing(int sessionId) => ListenState(
  sessionId: sessionId,
  revision: 1,
  phase: ListenPhase.playing,
  round: 0,
  position: 0,
  playToken: 1,
  assetId: 'v3',
  positionSeconds: 0,
  durationSeconds: 5,
  repeatOne: false,
  wantsPlay: true,
);

class _FakeListenRepository extends UnsupportedListenRepository {
  final List<ListenPlan> plans = [];
  final List<(int, ListenExitMode)> exits = [];
  Completer<void>? enterHold;
  ListenEnterFailure? failure;

  @override
  Future<ListenState> enter(ListenPlan plan) async {
    plans.add(plan);
    await enterHold?.future;
    final failure = this.failure;
    if (failure != null) throw ListenEnterException(failure);
    return _playing(plans.length);
  }

  @override
  Future<ListenExitResult> exit(int sessionId, ListenExitMode mode) async {
    exits.add((sessionId, mode));
    return ListenExitResult(
      sessionId: sessionId,
      positionSeconds: 0,
      wantsPlay: false,
      handedOff: mode == ListenExitMode.continueAndHandoff,
    );
  }
}

void main() {
  late _FakeListenRepository listen;

  Future<void> pumpPage(WidgetTester tester) async {
    listen = _FakeListenRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          listenRepositoryProvider.overrideWithValue(listen),
          assetSourceRepositoryProvider.overrideWithValue(
            FakeAssetSourceRepository(
              videosIds: const ['v1', 'v2', 'v3'],
              availabilityById: const {
                'v1': AssetAvailability.deviceLocal,
                'v2': AssetAvailability.iCloudNotDownloaded,
                'v3': AssetAvailability.deviceLocal,
              },
            ),
          ),
          mediaDisplayRepositoryProvider.overrideWithValue(
            FakeMediaDisplayRepository(),
          ),
          presentationMetadataRepositoryProvider.overrideWithValue(
            FakePresentationMetadataRepository(),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: waketokTheme(Brightness.light),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ListenDebugPage(),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets('lists on-device videos and sends them in the chosen order', (
    tester,
  ) async {
    await pumpPage(tester);
    expect(find.byKey(const Key('listenDebugVideo-v2')), findsNothing);
    await tapKey(tester, 'listenDebugVideo-v1');
    await tapKey(tester, 'listenDebugVideo-v3');
    await tapKey(tester, 'listenDebugOrder-oldestFirst');
    await tapKey(tester, 'listenDebugEnter');
    expect(listen.plans.single.orderedAssetIds, ['v3', 'v1']);
    expect(listen.plans.single.order, OrderPolicy.oldestFirst);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(listen.exits, [(1, ListenExitMode.discard)]);
  });

  testWidgets('closing the page while entering still leaves Listen mode', (
    tester,
  ) async {
    await pumpPage(tester);
    await tapKey(tester, 'listenDebugVideo-v1');
    listen.enterHold = Completer<void>();
    await tapKey(tester, 'listenDebugEnter');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(listen.exits, isEmpty);
    listen.enterHold!.complete();
    await tester.pumpAndSettle();
    expect(listen.exits, [(1, ListenExitMode.discard)]);
  });

  testWidgets('shows why Listen mode did not start', (tester) async {
    await pumpPage(tester);
    listen.failure = ListenEnterFailure.audioSession;
    await tapKey(tester, 'listenDebugVideo-v1');
    await tapKey(tester, 'listenDebugEnter');
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.listenDebugAudioSessionFailed), findsOneWidget);
  });

  testWidgets('Exit and keep playing uses continueAndHandoff', (tester) async {
    await pumpPage(tester);
    await tapKey(tester, 'listenDebugVideo-v1');
    await tapKey(tester, 'listenDebugEnter');
    await tapKey(tester, 'listenDebugExitContinue');
    expect(listen.exits, [(1, ListenExitMode.continueAndHandoff)]);
  });
}
