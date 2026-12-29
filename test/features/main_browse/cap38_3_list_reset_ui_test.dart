import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_session_providers.dart'
    show browseOrderPreferenceProvider;
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/main_browse/cap19_entry_layout.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/shared_mute_provider.dart';

import 'cap38_list_reset_rig.dart';

/// Cap 38.3: the reset button, the waiting state, the disabled controls and
/// the VoiceOver output, on the full Browse shell.

const _mask = Key('mainBrowseListResetMask');
const _wait = Key('mainBrowseListResetWait');
const _failed = Key('mainBrowseFeedResolveFailed');
const _sheet = Key('orderControlHalfSheet');
const _order = Key('mainBrowseOrderActionSlot');
const _icons = [
  Key('cap24MoreEntryIcon'),
  Key('cap25ShareEntryIcon'),
  Key('cap19EntryIcon'),
  Key('cap36MuteEntryIcon'),
];

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(_order));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.byKey(_sheet), findsOneWidget);
}

Future<void> _tapReset(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('orderControlReset')));
  await tester.pump();
}

bool _enabled(WidgetTester tester, Key key) =>
    tester.widget<InkWell>(find.byKey(key)).onTap != null;

double _opacity(WidgetTester tester, Key key) {
  final opacity = find.ancestor(
    of: find.byKey(key),
    matching: find.byType(Opacity),
  );
  return opacity.evaluate().isEmpty
      ? 1
      : tester.widget<Opacity>(opacity.first).opacity;
}

InkWell _orderInk(WidgetTester tester) => tester.widget<InkWell>(
  find.descendant(of: find.byKey(_order), matching: find.byType(InkWell)),
);

Finder _slotLabel(String text) =>
    find.descendant(of: find.byKey(_order), matching: find.text(text));

List<String> _queue(ListResetRig rig) => rig.container
    .read(browseSessionProvider)
    .requireValue
    .session
    .queue
    .orderedAssetIds;

List<String> _announced(WidgetTester tester) => [
  for (final a in tester.takeAnnouncements()) a.message,
];

void main() {
  testWidgets(
    'T-38.3-19 the button resets in the order selected in the sheet',
    (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      final reads = rig.sources.resolveCalls;
      await _openSheet(tester);
      await tester.tap(find.byKey(const Key('orderControlOption_oldestFirst')));
      await tester.pump();
      final hold = rig.holdNextRead();
      expect(_slotLabel('New first'), findsOneWidget);
      await _tapReset(tester);
      expect(rig.container.read(browseListResetProvider).active, isTrue);
      expect(_slotLabel('Old first'), findsOneWidget);
      // Not the Confirm path: the old list stays until the read completes.
      expect(rig.page.assetIdentifier, 'v1');
      hold.complete();
      await rig.work(30);

      expect(find.byKey(_sheet), findsNothing);
      expect(rig.sources.resolveCalls, reads + 1);
      expect(
        rig.container.read(browseOrderPreferenceProvider),
        OrderPolicy.oldestFirst,
      );
      expect(_queue(rig), ['v3', 'v2', 'v1']);
      expect(rig.page.assetIdentifier, 'v3');
      expect(rig.plays, greaterThan(0));
      await rig.dispose();
    },
  );

  testWidgets('T-38.3-19b an unchanged selection keeps the preference', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    await _openSheet(tester);
    await _tapReset(tester);
    await rig.work(30);
    expect(
      rig.container.read(browseOrderPreferenceProvider),
      OrderPolicy.newestFirst,
    );
    expect(_queue(rig), listResetVideos);
    await rig.dispose();
  });

  testWidgets('T-38.3-19c a failed reset keeps the new order for Retry', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    await _openSheet(tester);
    await tester.tap(find.byKey(const Key('orderControlOption_oldestFirst')));
    await tester.pump();
    rig.failReads = true;
    await _tapReset(tester);
    await rig.work(30);
    expect(find.byKey(_failed), findsOneWidget);
    expect(
      rig.container.read(browseOrderPreferenceProvider),
      OrderPolicy.oldestFirst,
    );
    expect(_slotLabel('Old first'), findsOneWidget);

    rig.failReads = false;
    await tester.tap(find.byKey(const Key('mainBrowseFeedRetry')));
    await rig.work(30);
    expect(_queue(rig), ['v3', 'v2', 'v1']);
    expect(rig.page.assetIdentifier, 'v3');
    await rig.dispose();
  });

  testWidgets('T-38.3-20 controls are disabled during a reset, then recover', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = ListResetRig(tester);
    await rig.pump(ids: const ['i1', 'i2'], photoIds: const {'i1', 'i2'});
    await rig.settleStill('i1');
    for (final key in _icons) {
      expect(_enabled(tester, key), isTrue, reason: '$key before');
    }
    final orderColor = tester
        .widget<Icon>(
          find.descendant(
            of: find.byKey(_order),
            matching: find.byIcon(Icons.expand_less),
          ),
        )
        .color!;

    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    // Both on the old picture and on the waiting screen.
    for (final frames in [2, 20]) {
      await rig.work(frames);
      for (final key in _icons) {
        expect(_enabled(tester, key), isFalse, reason: '$key during');
        expect(_opacity(tester, key), kActionColumnEntryIconDisabledOpacity);
      }
      expect(_orderInk(tester).onTap, isNull);
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byKey(_order),
                matching: find.byIcon(Icons.expand_less),
              ),
            )
            .color,
        orderColor.withValues(alpha: 0.35),
      );
      expect(
        tester.getSemantics(find.byKey(_order)).flagsCollection.isEnabled,
        Tristate.isFalse,
      );
    }

    // The Order slot is also visible on Settings.
    await tester.tap(find.byKey(const Key('mainBrowseNavSettingsSlot')));
    await rig.work(2);
    expect(
      rig.container.read(mainBrowseDestinationProvider),
      MainBrowseDestination.settings,
    );
    await tester.tap(find.byKey(_order), warnIfMissed: false);
    await rig.work(5);
    expect(find.byKey(_sheet), findsNothing);
    await tester.tap(find.byKey(const Key('mainBrowseNavBrowseSlot')));
    await rig.work(2);

    hold.complete();
    await done;
    await rig.work();
    await rig.settleStill('i1');
    for (final key in _icons) {
      expect(_enabled(tester, key), isTrue, reason: '$key after');
      expect(_opacity(tester, key), 1);
    }
    expect(_orderInk(tester).onTap, isNotNull);
    semantics.dispose();
    await rig.dispose();
  });

  testWidgets('T-38.3-20f Mute ignores taps during a reset, keeps its value', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    const mute = Key('cap36MuteEntryIcon');
    await tester.tap(find.byKey(mute));
    await tester.pump();
    expect(rig.container.read(sharedMuteProvider), isTrue);
    IconData? glyph() => tester
        .widget<Icon>(
          find.descendant(of: find.byKey(mute), matching: find.byType(Icon)),
        )
        .icon;
    final mutedGlyph = glyph();

    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    await rig.work(20);
    await tester.tap(find.byKey(mute), warnIfMissed: false);
    await tester.pump();
    expect(rig.container.read(sharedMuteProvider), isTrue);
    expect(glyph(), mutedGlyph);

    hold.complete();
    await done;
    await rig.work();
    expect(rig.container.read(sharedMuteProvider), isTrue);
    await tester.tap(find.byKey(mute));
    await tester.pump();
    expect(rig.container.read(sharedMuteProvider), isFalse);
    await rig.dispose();
  });

  for (final (name, icon, panel) in const [
    ('More', Key('cap24MoreEntryIcon'), Key('cap24MoreHalfSheet')),
    ('Add to Album', Key('cap19EntryIcon'), Key('cap19ActionsHalfSheet')),
    ('Share', Key('cap25ShareEntryIcon'), null),
  ]) {
    testWidgets('T-38.3-21 $name waiting on its check opens nothing', (
      tester,
    ) async {
      final rig = ListResetRig(tester);
      await rig.pump(ids: const ['i1', 'i2'], photoIds: const {'i1', 'i2'});
      await rig.settleStill('i1');
      expect(_enabled(tester, icon), isTrue);
      final probe = Completer<void>();
      rig.sources.beforeEachGetAssetAvailabilities = (_) => probe.future;
      await tester.tap(find.byKey(icon));
      await tester.pump();
      final hold = rig.holdNextRead();
      final done = rig.reset.start();
      await tester.pump();
      probe.complete();
      await rig.work(5);
      if (panel != null) {
        expect(find.byKey(panel), findsNothing);
      }
      expect(rig.share.callCount, 0);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      hold.complete();
      await done;
      await rig.dispose();
    });
  }

  testWidgets('T-38.3-22 old picture first, then black with a bare spinner', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    await rig.work(14);
    expect(rig.page.assetIdentifier, 'v1');
    expect(find.byKey(_wait), findsNothing);
    await rig.work(2);
    expect(currentFeedPage, findsNothing);
    expect(
      find.descendant(
        of: find.byKey(_wait),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('mainBrowseFeed')),
        matching: find.byType(Text),
      ),
      findsNothing,
    );
    hold.complete();
    await done;
    await rig.work();
    expect(find.byKey(_wait), findsNothing);
    expect(find.byKey(_mask), findsNothing);

    // Other loading states keep their text and get no mask.
    final other = rig.holdNextRead();
    rig.selectSource(SourceReference.photos);
    await rig.work(2);
    expect(find.byKey(const Key('mainBrowseFeedLoading')), findsOneWidget);
    expect(find.byKey(_wait), findsNothing);
    expect(find.byKey(_mask), findsNothing);
    other.complete();
    await rig.dispose();
  });

  testWidgets('T-38.3-a back from Settings on the wait, then another source', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final stuck = rig.holdNextRead();
    unawaited(rig.reset.start());
    await rig.work(20);
    rig.go(MainBrowseDestination.settings);
    await rig.work();
    rig.go(MainBrowseDestination.browse);
    await rig.work();
    expect(find.byKey(_wait), findsOneWidget);

    rig.selectSource(SourceReference.photos);
    await tester.pump();
    expect(find.byKey(_mask), findsNothing);
    expect(find.byKey(_wait), findsNothing);
    await rig.work();
    expect(rig.page.assetIdentifier, 'p1');
    expect(rig.page.activationSource.name, 'navigation');
    expect(rig.plays, greaterThan(0));
    stuck.complete();
    await rig.dispose();
  });

  testWidgets('a reset that failed in Settings, then another source: plays', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    rig.go(MainBrowseDestination.settings);
    await rig.work();
    rig.failReads = true;
    unawaited(rig.reset.start());
    await rig.work();
    rig.go(MainBrowseDestination.browse);
    await rig.work();
    expect(find.byKey(_failed), findsOneWidget);

    rig.failReads = false;
    rig.selectSource(SourceReference.photos);
    await rig.work();
    expect(rig.page.activationSource.name, 'navigation');
    expect(rig.plays, greaterThan(0));
    await rig.dispose();
  });

  testWidgets(
    'T-38.3-b reset from the sheet on Settings lands at 0 on Browse',
    (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      await rig.swipe(-500);
      expect(rig.page.assetIdentifier, 'v2');
      rig.go(MainBrowseDestination.settings);
      await rig.work();
      rig.playback.calls.clear();
      await _openSheet(tester);
      _announced(tester);
      await _tapReset(tester);
      await rig.work(30);
      expect(
        rig.container.read(mainBrowseDestinationProvider),
        MainBrowseDestination.settings,
      );
      expect(rig.plays, 0);
      expect(_announced(tester), isEmpty, reason: 'silent outside Browse');

      rig.go(MainBrowseDestination.browse);
      await rig.work();
      expect(rig.page.assetIdentifier, 'v1');
      expect(rig.page.activationSource.name, 'navigation');
      expect(rig.plays, greaterThan(0));
      expect(rig.playback.calls.where((c) => c.startsWith('seek')), isEmpty);
      await rig.dispose();
    },
  );

  testWidgets('T-38.3-c the old page leaves the semantics tree and returns', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = ListResetRig(tester);
    await rig.pump();
    final pageScroll = find.semantics.byAction(SemanticsAction.scrollUp);
    final label = find.semantics.byLabel('Resetting list');
    expect(pageScroll, findsOne);
    expect(label, findsNothing);

    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    await rig.work(3);
    expect(currentFeedPage, findsOneWidget);
    expect(pageScroll, findsNothing);
    expect(label, findsOne);
    await rig.work(20);
    expect(find.byKey(_wait), findsOneWidget);
    expect(label, findsOne);

    hold.complete();
    await done;
    await rig.work();
    expect(pageScroll, findsOne);
    expect(label, findsNothing);
    semantics.dispose();
    await rig.dispose();
  });

  testWidgets('T-38.3-d one tap on the mask keeps the video from autoplaying', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    final hold = rig.holdNextRead();
    final done = rig.reset.start();
    await tester.pump();
    bool paused() => rig.container.read(browseListResetProvider).pausedByUser;

    // Only a tap counts: no swipe, no long press.
    await tester.drag(find.byKey(_mask), const Offset(0, -300));
    await tester.pump();
    expect(rig.container.read(mainBrowseFeedIndexProvider), 0);
    await tester.longPress(find.byKey(_mask));
    await tester.pump();
    expect(paused(), isFalse);
    await tester.tap(find.byKey(_mask));
    expect(paused(), isTrue);

    hold.complete();
    await done;
    await rig.work();
    expect(rig.page.assetIdentifier, 'v1');
    expect(rig.plays, 0);
    await rig.dispose();
  });

  testWidgets('T-38.3-e Retry after a failed reset shows the wait at once', (
    tester,
  ) async {
    final rig = ListResetRig(tester);
    await rig.pump();
    rig.failReads = true;
    unawaited(rig.reset.start());
    await rig.work();
    expect(find.byKey(_failed), findsOneWidget);

    rig.failReads = false;
    final hold = rig.holdNextRead();
    await tester.tap(find.byKey(const Key('mainBrowseFeedRetry')));
    await tester.pump();
    expect(find.byKey(_wait), findsOneWidget);
    expect(find.byKey(_failed), findsNothing);
    hold.complete();
    await rig.work();
    expect(rig.page.assetIdentifier, 'v1');
    expect(rig.plays, greaterThan(0));
    await rig.dispose();
  });

  group('T-38.3-24 announcements', () {
    testWidgets('start and done, once each', (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      await _openSheet(tester);
      _announced(tester);
      final hold = rig.holdNextRead();
      await _tapReset(tester);
      expect(_announced(tester), ['Resetting list']);
      await rig.work(20);
      expect(_announced(tester), isEmpty, reason: 'the wait does not repeat');
      hold.complete();
      await rig.work();
      expect(_announced(tester), ['List reset']);
      await rig.dispose();
    });

    testWidgets('failure, and a failed Retry', (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      await _openSheet(tester);
      _announced(tester);
      rig.failReads = true;
      await _tapReset(tester);
      await rig.work();
      const both = ['Resetting list', 'Could not load this source.'];
      expect(_announced(tester), both);
      await rig.work(20);
      await tester.tap(find.byKey(const Key('mainBrowseFeedRetry')));
      await rig.work();
      expect(_announced(tester), both);
      await rig.dispose();
    });

    testWidgets('superseded: only the start', (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      await _openSheet(tester);
      _announced(tester);
      final stuck = rig.holdNextRead();
      await _tapReset(tester);
      await rig.work(5);
      rig.selectSource(SourceReference.photos);
      await rig.work();
      stuck.complete();
      await rig.work();
      expect(_announced(tester), ['Resetting list']);
      await rig.dispose();
    });

    testWidgets('an empty list is left to its own text', (tester) async {
      final rig = ListResetRig(tester);
      await rig.pump();
      await _openSheet(tester);
      _announced(tester);
      rig.sources.allIds = const [];
      await _tapReset(tester);
      await rig.work();
      expect(find.byKey(const Key('mainBrowseFeedEmpty')), findsOneWidget);
      expect(_announced(tester), ['Resetting list']);
      await rig.dispose();
    });
  });
}
