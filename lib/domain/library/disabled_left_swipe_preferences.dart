import 'package:waketok/domain/library/cap19_left_swipe_preferences.dart';

/// Left-swipe preferences that stay off. Reads return false; writes do nothing.
class DisabledLeftSwipePreferences implements Cap19LeftSwipePreferences {
  const DisabledLeftSwipePreferences();

  @override
  Future<bool> isLeftSwipeAddEnabled() async => false;

  @override
  Future<bool> isLeftSwipeGuideEnabled() async => false;

  @override
  Future<void> setLeftSwipeAddEnabled(bool value) async {}

  @override
  Future<void> setLeftSwipeGuideEnabled(bool value) async {}
}
