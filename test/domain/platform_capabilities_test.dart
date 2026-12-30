import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waketok/app/platform_capabilities_provider.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';

void main() {
  test('default capability provider is the iOS set', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final capabilities = container.read(platformCapabilitiesProvider);
    expect(capabilities.followsSystemLocale, PlatformCapabilities.ios.followsSystemLocale);
    expect(
      capabilities.settingsRequiresAppPermissionsStep,
      PlatformCapabilities.ios.settingsRequiresAppPermissionsStep,
    );
    expect(
      capabilities.accessScopeMayChangeWhileRunning,
      PlatformCapabilities.ios.accessScopeMayChangeWhileRunning,
    );
    expect(
      capabilities.hasLeftSwipeAddToAlbum,
      PlatformCapabilities.ios.hasLeftSwipeAddToAlbum,
    );
    expect(
      capabilities.accessStatusMayLagOnResume,
      PlatformCapabilities.ios.accessStatusMayLagOnResume,
    );
  });

  test('ios and android capability fields', () {
    expect(PlatformCapabilities.ios.followsSystemLocale, isTrue);
    expect(PlatformCapabilities.ios.settingsRequiresAppPermissionsStep, isFalse);
    expect(PlatformCapabilities.ios.accessScopeMayChangeWhileRunning, isFalse);
    expect(PlatformCapabilities.ios.hasLeftSwipeAddToAlbum, isTrue);
    expect(PlatformCapabilities.ios.accessStatusMayLagOnResume, isTrue);

    expect(PlatformCapabilities.android.followsSystemLocale, isFalse);
    expect(
      PlatformCapabilities.android.settingsRequiresAppPermissionsStep,
      isTrue,
    );
    expect(
      PlatformCapabilities.android.accessScopeMayChangeWhileRunning,
      isTrue,
    );
    expect(PlatformCapabilities.android.hasLeftSwipeAddToAlbum, isFalse);
    expect(PlatformCapabilities.android.accessStatusMayLagOnResume, isFalse);
  });

  test('Listen mode is on for iOS only', () {
    expect(PlatformCapabilities.ios.supportsListenMode, isTrue);
    expect(PlatformCapabilities.android.supportsListenMode, isFalse);
  });
}
