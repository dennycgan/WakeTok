import 'package:flutter/material.dart';
import 'package:waketok/spikes/android_poc_a1/android_poc_a1_apis.g.dart';
import 'package:waketok/spikes/android_poc_a1/poc_feed_order.dart';
import 'package:waketok/spikes/android_poc_a1/poc_feed_page.dart';
import 'package:waketok/spikes/android_poc_a1/poc_native_port.dart';
import 'package:waketok/spikes/android_poc_a1/poc_session.dart';
import 'package:waketok/spikes/android_poc_a1/poc_stats.dart';

class PocHomePage extends StatefulWidget {
  const PocHomePage({super.key});

  @override
  State<PocHomePage> createState() => _PocHomePageState();
}

class _PocHomePageState extends State<PocHomePage>
    implements AndroidPocA1FlutterApi {
  final AndroidPocA1Api _api = AndroidPocA1Api();
  final PocStatsBook _stats = PocStatsBook();
  late final PocFeedSession _session = PocFeedSession(
    port: PocNativePort(_api),
    stats: _stats,
  );

  bool _granted = false;
  bool _denied = false;
  bool _busy = false;
  String? _error;
  PocStorageCountsDto? _counts;

  @override
  void initState() {
    super.initState();
    AndroidPocA1FlutterApi.setUp(this);
    _session.onChanged = () {
      if (mounted) {
        setState(() {});
      }
    };
    _refreshPermission();
  }

  @override
  void dispose() {
    _session.dispose();
    AndroidPocA1FlutterApi.setUp(null);
    super.dispose();
  }

  Future<void> _refreshPermission() async {
    final bool granted = await _api.hasReadPermission();
    if (!mounted) {
      return;
    }
    setState(() {
      _granted = granted;
      _denied = false;
    });
    if (granted) {
      await _loadCounts();
    }
  }

  Future<void> _requestPermission() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bool granted = await _api.requestReadPermission();
      if (!mounted) {
        return;
      }
      setState(() {
        _granted = granted;
        _denied = !granted;
      });
      if (granted) {
        await _loadCounts();
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Could not request access.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _loadCounts() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final PocStorageCountsDto counts = await _api.queryCounts();
      if (mounted) {
        setState(() {
          _counts = counts;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not read the media library.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _openFeed(String storage) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final List<PocMediaItemDto> items = await _api.listMedia(storage);
      final List<PocMediaItemDto> ordered = buildPocFeedOrder(items);
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) {
            return PocFeedPage(
              api: _api,
              session: _session,
              items: ordered,
              storage: storage,
            );
          },
        ),
      );
      await _session.leaveCurrent();
      if (mounted) {
        setState(() {});
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not open this storage.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  void onFirstFrame(int requestId, int firstFrameMs) {
    _session.onFirstFrame(requestId, firstFrameMs);
  }

  @override
  void onPlaybackError(int requestId, String code) {
    _session.onPlaybackError(requestId, code);
  }

  @override
  void onVideoGeometry(
    int requestId,
    int width,
    int height,
    int rotationDegrees,
    double pixelWidthHeightRatio,
    bool applyRotation,
  ) {
    _session.onVideoGeometry(
      requestId,
      PocVideoGeometry(
        width: width,
        height: height,
        rotationDegrees: rotationDegrees,
        pixelWidthHeightRatio: pixelWidthHeightRatio,
        applyRotation: applyRotation,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF111111),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: _granted ? _buildGranted() : _buildPermission(),
        ),
      ),
    );
  }

  Widget _buildPermission() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          'This test page needs access to your photos and videos.',
          style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 20),
        ),
        const SizedBox(height: 16),
        if (_denied)
          const Text(
            'Access was not granted.',
            style: TextStyle(color: Color(0xFFFFCC80), fontSize: 16),
          ),
        const Spacer(),
        FilledButton(
          onPressed: _busy ? null : _requestPermission,
          child: Text(_denied ? 'Try again' : 'Allow access'),
        ),
      ],
    );
  }

  Widget _buildGranted() {
    final PocStorageCountsDto? counts = _counts;
    return ListView(
      children: <Widget>[
        const Text(
          'A1 playback test',
          style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 22),
        ),
        const SizedBox(height: 12),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Color(0xFFFF8A80))),
        if (counts != null) ...<Widget>[
          Text(
            'Internal: ${counts.internalPhotos} photos, ${counts.internalVideos} videos',
            style: const TextStyle(color: Color(0xFFFFFFFF)),
          ),
          Text(
            counts.hasSdCard
                ? 'SD card: ${counts.sdPhotos} photos, ${counts.sdVideos} videos'
                : 'SD card: none',
            style: const TextStyle(color: Color(0xFFFFFFFF)),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : () => _openFeed('internal'),
            child: const Text('Swipe internal storage'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed:
                _busy || !counts.hasSdCard ? null : () => _openFeed('sd'),
            child: const Text('Swipe SD card'),
          ),
        ],
        const SizedBox(height: 24),
        _statsBlock('Internal first', _stats.internal.first),
        _statsBlock('Internal repeat', _stats.internal.repeat),
        _statsBlock('SD first', _stats.sd.first),
        _statsBlock('SD repeat', _stats.sd.repeat),
      ],
    );
  }

  Widget _statsBlock(String title, PocVisitStats stats) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        '$title: attempts ${stats.attempts}, success ${stats.successes}, '
        'error ${stats.errors}, cancel ${stats.cancels}, '
        'cancel>=500ms ${stats.cancelsWaitedAtLeast500Ms}, '
        'p50 ${stats.p50 ?? '-'} p90 ${stats.p90 ?? '-'} max ${stats.maxMs ?? '-'}'
        '${stats.equationHolds ? '' : ' MISMATCH'}',
        style: const TextStyle(color: Color(0xFFEEEEEE), fontSize: 13),
      ),
    );
  }
}
