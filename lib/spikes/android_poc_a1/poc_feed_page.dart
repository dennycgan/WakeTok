import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:waketok/spikes/android_poc_a1/android_poc_a1_apis.g.dart';
import 'package:waketok/spikes/android_poc_a1/poc_constants.dart';
import 'package:waketok/spikes/android_poc_a1/poc_session.dart';

class PocFeedPage extends StatefulWidget {
  const PocFeedPage({
    super.key,
    required this.api,
    required this.session,
    required this.items,
    required this.storage,
  });

  final AndroidPocA1Api api;
  final PocFeedSession session;
  final List<PocMediaItemDto> items;
  final String storage;

  @override
  State<PocFeedPage> createState() => _PocFeedPageState();
}

class _PocFeedPageState extends State<PocFeedPage> with WidgetsBindingObserver {
  final PageController _controller = PageController();
  final Map<String, Uint8List> _thumbs = <String, Uint8List>{};
  final Set<String> _loading = <String>{};
  final Set<String> _failed = <String>{};
  final Map<String, int> _loadTokens = <String, int>{};
  final Map<String, PocMediaItemDto> _itemsByKey = <String, PocMediaItemDto>{};
  int _nextLoadToken = 0;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.onChanged = () {
      if (mounted) {
        setState(() {});
      }
    };
    if (widget.items.isNotEmpty) {
      _activate(0);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelOutOfWindow(const <String>{});
    widget.session.leaveCurrent();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      widget.session.leaveCurrent();
    } else if (state == AppLifecycleState.resumed && widget.items.isNotEmpty) {
      _activate(_index);
    }
  }

  Future<void> _activate(int index) async {
    _index = index;
    _loadWindow(index);
    await widget.session.becomeCurrent(
      item: widget.items[index],
      storage: widget.storage,
    );
  }

  List<int> _windowIndexes(int index) {
    return <int>[
      index,
      if (index + 1 < widget.items.length) index + 1,
      if (index - 1 >= 0) index - 1,
    ];
  }

  Set<String> _windowKeys(int index) {
    return _windowIndexes(index)
        .map((int i) => widget.session.itemKey(widget.items[i]))
        .toSet();
  }

  void _loadWindow(int index) {
    final Set<String> keep = _windowKeys(index);
    _thumbs.removeWhere((String key, Uint8List _) => !keep.contains(key));
    _cancelOutOfWindow(keep);
    for (final int i in _windowIndexes(index)) {
      _enqueueThumb(widget.items[i]);
    }
  }

  void _cancelOutOfWindow(Set<String> keep) {
    final List<String> leaving =
        _loading.where((String key) => !keep.contains(key)).toList();
    for (final String key in leaving) {
      final PocMediaItemDto? item = _itemsByKey[key];
      if (item != null) {
        widget.api.cancelThumbnail(item.volume, item.mediaId, item.isVideo);
      }
      _loadTokens.remove(key);
      _loading.remove(key);
    }
  }

  void _enqueueThumb(PocMediaItemDto item) {
    final String key = widget.session.itemKey(item);
    _itemsByKey[key] = item;
    if (_thumbs.containsKey(key) ||
        _loading.contains(key) ||
        _failed.contains(key)) {
      return;
    }
    if (_loading.length >= pocMaxThumbnailLoads) {
      return;
    }
    final int token = ++_nextLoadToken;
    _loadTokens[key] = token;
    _loading.add(key);
    widget.api.loadThumbnail(item.volume, item.mediaId, item.isVideo).then((
      Uint8List? bytes,
    ) {
      if (_loadTokens[key] != token) {
        if (mounted) {
          _pumpThumbs();
        }
        return;
      }
      _loadTokens.remove(key);
      _loading.remove(key);
      if (!mounted) {
        return;
      }
      if (!_windowKeys(_index).contains(key)) {
        _pumpThumbs();
        return;
      }
      if (bytes == null) {
        _failed.add(key);
      } else {
        _thumbs[key] = bytes;
        setState(() {});
      }
      _pumpThumbs();
    });
  }

  void _pumpThumbs() {
    if (!mounted) {
      return;
    }
    _loadWindow(_index);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return const Scaffold(
        backgroundColor: Color(0xFF000000),
        body: Center(
          child: Text(
            'No items in this storage.',
            style: TextStyle(color: Color(0xFFFFFFFF)),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: PageView.builder(
        controller: _controller,
        scrollDirection: Axis.vertical,
        itemCount: widget.items.length,
        onPageChanged: _activate,
        itemBuilder: (BuildContext context, int index) {
          return PocFeedItemView(
            item: widget.items[index],
            thumb: _thumbs[widget.session.itemKey(widget.items[index])],
            isCurrent: index == _index,
            session: widget.session,
          );
        },
      ),
    );
  }
}

class PocFeedItemView extends StatelessWidget {
  const PocFeedItemView({
    super.key,
    required this.item,
    required this.thumb,
    required this.isCurrent,
    required this.session,
  });

  final PocMediaItemDto item;
  final Uint8List? thumb;
  final bool isCurrent;
  final PocFeedSession session;

  @override
  Widget build(BuildContext context) {
    final int? textureId = session.textureId;
    final bool showVideo =
        isCurrent &&
        item.isVideo &&
        !session.coverVisible &&
        session.geometry != null &&
        textureId != null;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        const ColoredBox(color: Color(0xFF000000)),
        if (thumb != null)
          Image.memory(thumb!, fit: BoxFit.contain, gaplessPlayback: true),
        if (showVideo)
          PocVideoSurface(textureId: textureId, geometry: session.geometry!),
        if (isCurrent && session.errorLine != null)
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                session.errorLine!,
                style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 16),
              ),
            ),
          ),
      ],
    );
  }
}

class PocVideoSurface extends StatelessWidget {
  const PocVideoSurface({
    super.key,
    required this.textureId,
    required this.geometry,
  });

  final int textureId;
  final PocVideoGeometry geometry;

  @override
  Widget build(BuildContext context) {
    final int rotation =
        geometry.applyRotation ? geometry.rotationDegrees % 360 : 0;
    final double displayWidth = geometry.width * geometry.pixelWidthHeightRatio;
    final double displayHeight = geometry.height.toDouble();
    final bool swapTexture = rotation == 90 || rotation == 270;
    Widget texture = SizedBox(
      width: swapTexture ? geometry.height.toDouble() : geometry.width.toDouble(),
      height: swapTexture ? geometry.width.toDouble() : geometry.height.toDouble(),
      child: Texture(textureId: textureId),
    );
    if (rotation != 0) {
      texture = RotatedBox(quarterTurns: rotation ~/ 90, child: texture);
    }
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        key: const Key('poc-video-display'),
        width: displayWidth <= 0 ? 1 : displayWidth,
        height: displayHeight <= 0 ? 1 : displayHeight,
        child: FittedBox(fit: BoxFit.fill, child: texture),
      ),
    );
  }
}
