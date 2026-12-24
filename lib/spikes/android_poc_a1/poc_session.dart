import 'dart:async';

import 'package:waketok/features/main_browse/feed_media_request_gate.dart';
import 'package:waketok/features/main_browse/layer2_dwell.dart';
import 'package:waketok/spikes/android_poc_a1/android_poc_a1_apis.g.dart';
import 'package:waketok/spikes/android_poc_a1/poc_constants.dart';
import 'package:waketok/spikes/android_poc_a1/poc_stats.dart';

abstract class PocPlaybackPort {
  Future<int> bindAndPlay({
    required int requestId,
    required PocMediaItemDto item,
    required String storage,
  });

  Future<void> stopPlayback();
}

class PocVideoGeometry {
  const PocVideoGeometry({
    required this.width,
    required this.height,
    required this.rotationDegrees,
    required this.pixelWidthHeightRatio,
    required this.applyRotation,
  });

  final int width;
  final int height;
  final int rotationDegrees;
  final double pixelWidthHeightRatio;
  final bool applyRotation;
}

/// Feed control and first-frame accounting. The UI reads [coverVisible].
class PocFeedSession {
  PocFeedSession({
    required this.port,
    required this.stats,
    DateTime Function()? clock,
    this.dwell = pocBindDwell,
  }) : clock = clock ?? DateTime.now;

  final PocPlaybackPort port;
  final PocStatsBook stats;
  final DateTime Function() clock;
  final Duration dwell;
  final FeedMediaRequestGate gate = FeedMediaRequestGate();
  final Set<String> _seenVideos = <String>{};

  Timer? _dwellTimer;
  int _generation = 0;
  int _requestSerial = 0;
  int? _activeRequestId;
  DateTime? _bindStartedAt;
  DateTime? _becameCurrentAt;
  PocMediaItemDto? _currentItem;
  String _storage = 'internal';
  bool _attemptOpen = false;
  bool _acceptedFirstFrame = false;
  bool coverVisible = true;
  String? errorLine;
  PocVideoGeometry? geometry;
  int? textureId;
  void Function()? onChanged;

  String itemKey(PocMediaItemDto item) => '${item.volume}:${item.mediaId}';

  Future<void> becomeCurrent({
    required PocMediaItemDto item,
    required String storage,
  }) async {
    // Capture generation and start the dwell clock before any await. A late
    // return from leave/stop must not bind after the page has already gone.
    leaveCurrent();
    _storage = storage;
    _currentItem = item;
    coverVisible = true;
    errorLine = null;
    geometry = null;
    textureId = null;
    final int generation = gate.begin();
    _generation = generation;
    _becameCurrentAt = clock();
    onChanged?.call();
    if (!item.isVideo) {
      return;
    }
    final Duration wait = remainingLayer2Dwell(
      n: dwell,
      elapsed: clock().difference(_becameCurrentAt!),
    );
    _dwellTimer = Timer(wait, () {
      unawaited(_bindIfCurrent(generation, item, storage));
    });
  }

  Future<void> leaveCurrent() async {
    _leaveCurrentNow();
  }

  void _leaveCurrentNow() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    gate.begin();
    if (_attemptOpen && !_acceptedFirstFrame) {
      final int waitedMs =
          clock().difference(_bindStartedAt ?? clock()).inMilliseconds;
      stats.forStorage(_storage).visit(isFirst: _isFirstVisit()).recordCancel(
        waitedMs,
      );
      _attemptOpen = false;
    }
    _activeRequestId = null;
    _acceptedFirstFrame = false;
    _currentItem = null;
    coverVisible = true;
    errorLine = null;
    textureId = null;
    unawaited(port.stopPlayback());
    onChanged?.call();
  }

  void onFirstFrame(int requestId, int firstFrameMs) {
    if (!_isActiveRequest(requestId) || _acceptedFirstFrame) {
      return;
    }
    _acceptedFirstFrame = true;
    _attemptOpen = false;
    coverVisible = false;
    errorLine = null;
    stats
        .forStorage(_storage)
        .visit(isFirst: _isFirstVisit())
        .recordSuccess(firstFrameMs);
    onChanged?.call();
  }

  void onPlaybackError(int requestId, String code) {
    if (!_isActiveRequest(requestId)) {
      return;
    }
    if (_acceptedFirstFrame) {
      errorLine = 'This video cannot be played.';
      onChanged?.call();
      return;
    }
    _attemptOpen = false;
    coverVisible = true;
    errorLine = 'This video cannot be played.';
    stats.forStorage(_storage).visit(isFirst: _isFirstVisit()).recordError();
    onChanged?.call();
  }

  void onVideoGeometry(int requestId, PocVideoGeometry next) {
    if (!_isActiveRequest(requestId)) {
      return;
    }
    geometry = next;
    onChanged?.call();
  }

  Future<void> _bindIfCurrent(
    int generation,
    PocMediaItemDto item,
    String storage,
  ) async {
    if (!gate.isCurrent(generation) || _currentItem == null) {
      return;
    }
    final int requestId = ++_requestSerial;
    _activeRequestId = requestId;
    _bindStartedAt = clock();
    _attemptOpen = true;
    _acceptedFirstFrame = false;
    final bool isFirst = _seenVideos.add(itemKey(item));
    stats.forStorage(storage).visit(isFirst: isFirst).recordAttempt();
    _lastVisitWasFirst = isFirst;
    onChanged?.call();
    final int nextTextureId = await port.bindAndPlay(
      requestId: requestId,
      item: item,
      storage: storage,
    );
    if (!_isActiveRequest(requestId)) {
      return;
    }
    textureId = nextTextureId;
    onChanged?.call();
  }

  bool _lastVisitWasFirst = true;

  bool _isFirstVisit() => _lastVisitWasFirst;

  bool _isActiveRequest(int requestId) {
    return _activeRequestId == requestId && gate.isCurrent(_generation);
  }

  void dispose() {
    _dwellTimer?.cancel();
  }
}
