import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/authorization/photos_access.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';
import 'package:waketok/features/authorization/permission_blocked_page.dart';
import 'package:waketok/l10n/app_localizations.dart';

void main() {
  Future<void> pumpBlocked(
    WidgetTester tester,
    PlatformCapabilities capabilities,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformCapabilitiesProvider.overrideWithValue(capabilities),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: waketokTheme(Brightness.light),
          home: const PermissionBlockedPage(access: PhotosAccess.denied),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('default capabilities show the existing blocked body', (
    tester,
  ) async {
    await pumpBlocked(tester, PlatformCapabilities.ios);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.permissionBlockedBody), findsOneWidget);
    expect(find.text(l10n.permissionBlockedBodyAppPermissions), findsNothing);
  });

  testWidgets('android capabilities show the Permissions blocked body', (
    tester,
  ) async {
    await pumpBlocked(tester, PlatformCapabilities.android);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l10n.permissionBlockedBodyAppPermissions), findsOneWidget);
    expect(find.text(l10n.permissionBlockedBody), findsNothing);
  });
}
