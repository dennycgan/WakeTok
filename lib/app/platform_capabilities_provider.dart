import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/domain/platform/platform_capabilities.dart';

/// Bound at the composition root. The default is the iOS capability set.
final platformCapabilitiesProvider = Provider<PlatformCapabilities>((ref) {
  return PlatformCapabilities.ios;
});
