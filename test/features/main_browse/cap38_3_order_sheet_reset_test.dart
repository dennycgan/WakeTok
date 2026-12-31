import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/browse/browse_list_reset.dart';
import 'package:waketok/app/browse/browse_session_providers.dart'
    show browseOrderPreferenceProvider;
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/features/authorization/photos_authorization_notifier.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/main_browse/browse_magnification.dart';
import 'package:waketok/features/main_browse/magnification_reset_button.dart';
import 'package:waketok/features/main_browse/main_browse_providers.dart';
import 'package:waketok/features/main_browse/order_control_half_sheet.dart';
import 'package:waketok/l10n/app_localizations.dart';

import '../../library_smoke/fake_asset_source_repository.dart';
import '../../library_smoke/fake_playback_repository.dart';
import '../authorization/permission_ui_test_harness.dart';

/// Cap 38.3: the reset button inside the order sheet, without the Browse
/// shell. Chinese runs first, on the square test font, which matches
/// full-width glyphs; English then loads Roboto for realistic widths.

const _reset = Key('orderControlReset');
const _open = Key('orderSheetTestOpen');

Future<void> _loadRoboto() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('$dir/Roboto-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

class _StallingSession extends BrowseSessionNotifier {
  _StallingSession(this.gate);

  final Completer<void> gate;

  @override
  Future<bool> applyConfirmedOrderPreference(OrderPolicy confirmed) async {
    await gate.future;
    // What a superseded Confirm returns today.
    return true;
  }
}

Future<ProviderContainer> _pumpHost(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  double textScale = 1,
  Completer<void>? confirmGate,
  FakeAssetSourceRepository? sources,
}) async {
  tester.view.physicalSize = const Size(375, 667);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      assetSourceRepositoryProvider.overrideWithValue(
        sources ??
            FakeAssetSourceRepository(
              allIds: const ['a', 'b'],
              // Cap 40.4b: T-38.3-23 measures "switch only" (≤400). Without
              // videosIds the empty-intersect hint adds a second line.
              videosIds: const ['a', 'b'],
            ),
      ),
      browseEmptyRetryDelaysProvider.overrideWithValue(const []),
      playbackRepositoryProvider.overrideWithValue(FakePlaybackRepository()),
      photosAuthorizationRepositoryProvider.overrideWithValue(
        ControllablePhotosAuthorizationRepository(PhotosAccess.full),
      ),
      if (confirmGate != null)
        browseSessionProvider.overrideWith(() => _StallingSession(confirmGate)),
    ],
  );
  addTearDown(container.dispose);
  await container.read(browseSessionProvider.future);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        theme: waketokTheme(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: _open,
              onPressed: () => showOrderControlHalfSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_open));
  await tester.pumpAndSettle();
  return container;
}

RenderParagraph _paragraph(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    );

void main() {
  testWidgets('the magnification Reset uses the same icon', (tester) async {
    Icon iconIn(Key key) => tester.widget<Icon>(
      find.descendant(of: find.byKey(key), matching: find.byType(Icon)),
    );
    final container = await _pumpHost(tester);
    final sheetIcon = iconIn(_reset);

    container.read(browseMagnificationProvider.notifier).setStillMagnified(true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: waketokTheme(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: MagnificationResetButton(overlaySnapshot: null),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final pillIcon = iconIn(const Key('magnificationResetButton'));
    expect(pillIcon.icon, sheetIcon.icon);
    expect(pillIcon.size, sheetIcon.size);
    expect(pillIcon.color, sheetIcon.color);
  });

  const zh = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
  void fits(Locale locale) {
    // 1.15 stands in for Bold Text, which draws English about 10% wider.
    for (final scale in const [1.0, 1.15]) {
      testWidgets('T-38.3-23 375x667 $locale at $scale fits', (tester) async {
        await _pumpHost(tester, locale: locale, textScale: scale);
        final l10n = await AppLocalizations.delegate.load(locale);
        for (final text in [
          l10n.mainBrowseOrderSheetTitle,
          l10n.mainBrowseOrderSheetReset,
        ]) {
          final paragraph = _paragraph(tester, text);
          expect(paragraph.didExceedMaxLines, isFalse, reason: text);
          expect(
            paragraph.getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(paragraph.size.width),
            reason: '$text is cut off',
          );
        }
        final button = tester.getRect(find.byKey(_reset));
        expect(button.height, greaterThanOrEqualTo(44));
        expect(button.width, greaterThanOrEqualTo(44));
        expect(button.right, 375 - 16);
        expect(tester.takeException(), isNull);
        final slack =
            button.left -
            tester.getRect(find.text(l10n.mainBrowseOrderSheetTitle)).left -
            _paragraph(
              tester,
              l10n.mainBrowseOrderSheetTitle,
            ).getMaxIntrinsicWidth(double.infinity);
        final sheet = tester.getSize(find.byType(OrderControlHalfSheet));
        expect(sheet.height, lessThanOrEqualTo(400));
        // ignore: avoid_print
        print('order sheet $locale x$scale: ${sheet.height} slack $slack');
      });
    }
  }

  fits(zh);
  group('Roboto', () {
    setUpAll(_loadRoboto);
    fits(const Locale('en'));
  });

  testWidgets('T-38.3-24 the button reads its full label', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpHost(tester);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(
      tester.getSemantics(find.byKey(_reset)),
      isSemantics(
        label: l10n.mainBrowseOrderSheetResetSemantics,
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('T-38.3-19b an unchanged selection keeps a null preference', (
    tester,
  ) async {
    final container = await _pumpHost(tester);
    expect(container.read(browseOrderPreferenceProvider), isNull);
    await tester.tap(find.byKey(_reset));
    await tester.pumpAndSettle();
    expect(find.byType(OrderControlHalfSheet), findsNothing);
    expect(container.read(browseOrderPreferenceProvider), isNull);
  });

  testWidgets('T-38.3-19 a reset during Confirm pops once, keeps the index', (
    tester,
  ) async {
    final gate = Completer<void>();
    final read = Completer<void>();
    final sources = FakeAssetSourceRepository(allIds: const ['a', 'b']);
    final container = await _pumpHost(
      tester,
      confirmGate: gate,
      sources: sources,
    );
    sources.beforeEachResolve = (_) => read.future;
    await tester.tap(find.byKey(const Key('orderControlOption_newestFirst')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('orderControlConfirm')));
    await tester.pump();
    await tester.tap(find.byKey(_reset));
    await tester.pump();
    expect(container.read(browseListResetProvider).active, isTrue);
    await tester.pump(const Duration(milliseconds: 50));
    // The sheet is still mounted in its exit animation.
    expect(find.byType(OrderControlHalfSheet), findsOneWidget);
    container.read(mainBrowseFeedIndexProvider.notifier).setIndex(1);
    gate.complete();
    await tester.pumpAndSettle();
    expect(container.read(mainBrowseFeedIndexProvider), 1);
    expect(find.byType(OrderControlHalfSheet), findsNothing);
    expect(find.byKey(_open), findsOneWidget);
    read.complete();
    await tester.pumpAndSettle();
    expect(container.read(browseListResetProvider).active, isFalse);
  });
}
