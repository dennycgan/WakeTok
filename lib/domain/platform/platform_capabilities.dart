/// Immutable product capabilities injected at the composition root (ADR-A002).
///
/// Features read these values. They do not inspect the host platform.
class PlatformCapabilities {
  const PlatformCapabilities({
    required this.followsSystemLocale,
    required this.settingsRequiresAppPermissionsStep,
    required this.accessScopeMayChangeWhileRunning,
    required this.hasLeftSwipeAddToAlbum,
    required this.accessStatusMayLagOnResume,
    this.preservesDelayedReleaseVelocity = false,
    this.hasSystemBack = false,
    this.ignoresScrubLiftJitter = false,
  });

  /// iOS defaults. Unoverridden providers keep today's behaviour.
  static const ios = PlatformCapabilities(
    followsSystemLocale: true,
    settingsRequiresAppPermissionsStep: false,
    accessScopeMayChangeWhileRunning: false,
    hasLeftSwipeAddToAlbum: true,
    accessStatusMayLagOnResume: true,
  );

  /// Android values for Cap A2.
  static const android = PlatformCapabilities(
    followsSystemLocale: false,
    settingsRequiresAppPermissionsStep: true,
    accessScopeMayChangeWhileRunning: true,
    hasLeftSwipeAddToAlbum: false,
    accessStatusMayLagOnResume: false,
    preservesDelayedReleaseVelocity: true,
    hasSystemBack: true,
    ignoresScrubLiftJitter: true,
  );

  /// When true, the UI follows the device language. When false, it stays English.
  final bool followsSystemLocale;

  /// When true, Settings needs an extra Permissions step before access can change.
  final bool settingsRequiresAppPermissionsStep;

  /// When true, photo access can change while the app stays running.
  final bool accessScopeMayChangeWhileRunning;

  /// When true, a left swipe can add the current item to the WakeTok album.
  final bool hasLeftSwipeAddToAlbum;

  /// When true, Photos access can still be stale briefly after returning to the foreground.
  final bool accessStatusMayLagOnResume;

  /// Preserve recent scroll velocity when the last move precedes a late up.
  final bool preservesDelayedReleaseVelocity;

  /// Handle system Back in Settings and the order sheet.
  final bool hasSystemBack;

  /// On scrub release, keep the second the finger rested on when the lift only
  /// jitters the finger by a pixel or so.
  final bool ignoresScrubLiftJitter;
}
