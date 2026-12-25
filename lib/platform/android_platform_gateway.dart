import 'package:waketok/platform/generated/waketok_platform_apis.g.dart'
    as pigeon;

/// Android-only host API adapter. Cap A2 wraps [openAppSettings] only.
class AndroidPlatformGateway {
  AndroidPlatformGateway({pigeon.AndroidPlatformApi? api})
    : _api = api ?? pigeon.AndroidPlatformApi();

  final pigeon.AndroidPlatformApi _api;

  Future<void> openAppSettings() => _api.openAppSettings();
}
