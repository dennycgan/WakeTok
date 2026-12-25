import 'dart:collection';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class DelayedReleaseScrollBehavior extends MaterialScrollBehavior {
  const DelayedReleaseScrollBehavior();

  @override
  GestureVelocityTrackerBuilder velocityTrackerBuilder(BuildContext context) {
    return (event) => DelayedReleaseVelocityTracker(event.kind);
  }
}

/// Keeps Flutter's fit and sample timestamps when the up event arrives late.
class DelayedReleaseVelocityTracker extends VelocityTracker {
  DelayedReleaseVelocityTracker(super.kind) : super.withKind();

  // Match the history and elapsed-millisecond check in Flutter 3.41.9.
  static const _historySize = 20;
  static const _flutterTimeoutMs = 40;
  static const _releaseLimit = Duration(milliseconds: 150);

  final _samples = ListQueue<(Duration, Offset)>(_historySize);
  final _sinceMove = GestureBinding.instance.samplingClock.stopwatch();

  @override
  void addPosition(Duration time, Offset position) {
    if (_samples.length == _historySize) _samples.removeFirst();
    _samples.addLast((time, position));
    _sinceMove
      ..start()
      ..reset();
    super.addPosition(time, position);
  }

  @override
  VelocityEstimate? getVelocityEstimate() {
    final elapsed = _sinceMove.elapsed;
    if (elapsed.inMilliseconds <= _flutterTimeoutMs ||
        elapsed > _releaseLimit) {
      return super.getVelocityEstimate();
    }

    // Replaying immediately avoids the wall-clock timeout. Flutter still
    // rejects sparse samples and breaks in the original motion.
    final tracker = VelocityTracker.withKind(kind);
    for (final (time, position) in _samples) {
      tracker.addPosition(time, position);
    }
    return tracker.getVelocityEstimate();
  }
}
