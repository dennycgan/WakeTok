import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:waketok/core/theme/waketok_theme.dart';
import 'package:waketok/domain/library/asset_availability.dart';
import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/listen/listen_repository.dart';
import 'package:waketok/domain/session/order_policy.dart';
import 'package:waketok/domain/source/source_reference.dart';
import 'package:waketok/features/library_smoke/asset_source_providers.dart';
import 'package:waketok/features/library_smoke/playback_providers.dart';
import 'package:waketok/features/library_smoke/presentation_providers.dart';
import 'package:waketok/features/listen_debug/listen_providers.dart';
import 'package:waketok/l10n/app_localizations.dart';

const _maxVideos = 50;

/// Cap 39 device-test page. Not in Release builds; shows no video picture.
/// Leaving the page leaves Listen mode.
class ListenDebugPage extends ConsumerStatefulWidget {
  const ListenDebugPage({super.key});

  @override
  ConsumerState<ListenDebugPage> createState() => _ListenDebugPageState();
}

class _Video {
  const _Video(this.id, this.name, this.seconds);

  final String id;
  final String? name;
  final double? seconds;
}

class _ListenDebugPageState extends ConsumerState<ListenDebugPage> {
  late final ListenRepository _listen;
  StreamSubscription<ListenState>? _subscription;

  /// Newest first. Null while loading.
  List<_Video>? _videos;
  bool _loadFailed = false;
  final Set<String> _selected = {};

  OrderPolicy _order = OrderPolicy.newestFirst;
  bool _repeatOne = false;
  ListenState _state = ListenState.inactive;
  List<String> _roundIds = const [];
  ListenEnterFailure? _enterFailure;

  @override
  void initState() {
    super.initState();
    _listen = ref.read(listenRepositoryProvider);
    _subscription = _listen.states.listen(_onState);
    unawaited(_adoptCurrentState());
    unawaited(_loadVideos());
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    if (_state.isActive) {
      unawaited(_listen.exit(_state.sessionId, ListenExitMode.discard));
    }
    super.dispose();
  }

  Future<void> _adoptCurrentState() async {
    final state = await _listen.currentState();
    if (!mounted) return;
    if (state.isActive) _repeatOne = state.repeatOne;
    _onState(state);
  }

  void _onState(ListenState state) {
    if (!mounted) return;
    final roundChanged =
        state.sessionId != _state.sessionId || state.round != _state.round;
    setState(() => _state = state);
    if (state.isActive && (roundChanged || _roundIds.isEmpty)) {
      unawaited(_loadRoundOrder(state.sessionId));
    }
  }

  Future<void> _loadRoundOrder(int sessionId) async {
    final ids = await _listen.currentOrder(sessionId);
    if (mounted && ids != null) setState(() => _roundIds = ids);
  }

  Future<void> _loadVideos() async {
    final sources = ref.read(assetSourceRepositoryProvider);
    try {
      final resolved = await sources.resolve(SourceReference.videos);
      final ids = resolved.assetIdentifiers;
      final local = <String>[];
      for (
        var i = 0;
        i < ids.length && local.length < _maxVideos;
        i += _maxVideos
      ) {
        final batch = ids.skip(i).take(_maxVideos).toList();
        final found = await sources.getAssetAvailabilities(batch);
        if (!mounted) return;
        local.addAll(
          batch.where((id) => found[id] == AssetAvailability.deviceLocal),
        );
      }
      final videos = await Future.wait(local.take(_maxVideos).map(_describe));
      if (mounted) setState(() => _videos = videos);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<_Video> _describe(String id) async {
    final names = ref.read(presentationMetadataRepositoryProvider);
    final media = ref.read(mediaDisplayRepositoryProvider);
    String? name;
    double? seconds;
    try {
      name = await names.requestPresentationFileName(id);
      seconds = (await media.requestPlayableVideo(id)).durationSeconds;
    } catch (_) {
      // The row still works without its name or duration.
    }
    return _Video(id, name, seconds);
  }

  Future<void> _enter() async {
    final ids = [
      for (final video in _videos ?? const <_Video>[])
        if (_selected.contains(video.id)) video.id,
    ];
    final ordered = switch (_order) {
      OrderPolicy.newestFirst => ids,
      OrderPolicy.oldestFirst => ids.reversed.toList(),
      OrderPolicy.shuffle => ids..shuffle(),
    };
    final fallbackTitle = AppLocalizations.of(context)!.listenDebugVideo;
    setState(() => _enterFailure = null);
    try {
      final state = await _listen.enter(
        ListenPlan(
          orderedAssetIds: ordered,
          order: _order,
          repeatOne: _repeatOne,
          fallbackTitle: fallbackTitle,
        ),
      );
      if (mounted) {
        _onState(state);
      } else {
        // The page closed first, so dispose() did not know this session.
        await _listen.exit(state.sessionId, ListenExitMode.discard);
      }
    } on ListenEnterException catch (error) {
      if (mounted) setState(() => _enterFailure = error.failure);
    }
  }

  void _setRepeatOne(bool value) {
    setState(() => _repeatOne = value);
    if (_state.isActive) {
      unawaited(_listen.setRepeatOne(_state.sessionId, value));
    }
  }

  String _name(AppLocalizations l10n, String? id) {
    for (final video in _videos ?? const <_Video>[]) {
      if (video.id == id) return video.name ?? l10n.listenDebugVideo;
    }
    return l10n.listenDebugVideo;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<WakeTokTokens>()!;
    final videos = _videos;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.listenDebugTitle, style: tokens.titlePage)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _controls(l10n),
          ),
          const Divider(),
          Expanded(
            child: _loadFailed
                ? Center(child: Text(l10n.listenDebugLoadFailed))
                : videos == null
                ? const Center(child: CircularProgressIndicator())
                : videos.isEmpty
                ? Center(child: Text(l10n.listenDebugNoVideos))
                : ListView(
                    children: [for (final video in videos) _row(l10n, video)],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _row(AppLocalizations l10n, _Video video) {
    final seconds = video.seconds;
    return CheckboxListTile(
      key: Key('listenDebugVideo-${video.id}'),
      value: _selected.contains(video.id),
      title: Text(video.name ?? l10n.listenDebugVideo),
      subtitle: seconds == null
          ? null
          : Text(l10n.listenDebugSeconds(seconds.round())),
      onChanged: (selected) => setState(() {
        if (selected ?? false) {
          _selected.add(video.id);
        } else {
          _selected.remove(video.id);
        }
      }),
    );
  }

  Widget _controls(AppLocalizations l10n) {
    final id = _state.sessionId;
    final active = _state.isActive;
    Widget button(String key, String label, VoidCallback? onPressed) =>
        OutlinedButton(key: Key(key), onPressed: onPressed, child: Text(label));
    final failure = switch (_enterFailure) {
      null => null,
      ListenEnterFailure.invalidPlan => l10n.listenDebugInvalidPlan,
      ListenEnterFailure.audioSession => l10n.listenDebugAudioSessionFailed,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_stateText(l10n), key: const Key('listenDebugState')),
        if (active)
          Text(
            _roundIds.map((id) => _name(l10n, id)).join(' → '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        if (failure != null) Text(failure),
        Wrap(
          spacing: 8,
          children: [
            for (final (order, label) in [
              (OrderPolicy.newestFirst, l10n.mainBrowseOrderSheetNewest),
              (OrderPolicy.oldestFirst, l10n.mainBrowseOrderSheetOldest),
              (OrderPolicy.shuffle, l10n.mainBrowseOrderSheetShuffle),
            ])
              ChoiceChip(
                key: Key('listenDebugOrder-${order.name}'),
                label: Text(label),
                selected: _order == order,
                onSelected: (_) => setState(() => _order = order),
              ),
            FilterChip(
              key: const Key('listenDebugRepeatOne'),
              label: Text(l10n.listenDebugRepeatOne),
              selected: _repeatOne,
              onSelected: _setRepeatOne,
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            button(
              'listenDebugEnter',
              l10n.listenDebugEnter,
              _selected.isEmpty ? null : _enter,
            ),
            button(
              'listenDebugExit',
              l10n.listenDebugExit,
              active
                  ? () => _listen.exit(id, ListenExitMode.discard)
                  : null,
            ),
            button(
              'listenDebugExitContinue',
              l10n.listenDebugExitContinue,
              active
                  ? () =>
                        _listen.exit(id, ListenExitMode.continueAndHandoff)
                  : null,
            ),
            button(
              'listenDebugPrevious',
              l10n.listenDebugPrevious,
              active ? () => _listen.previous(id) : null,
            ),
            button(
              'listenDebugPlay',
              l10n.listenDebugPlay,
              active ? () => _listen.play(id) : null,
            ),
            button(
              'listenDebugPause',
              l10n.listenDebugPause,
              active ? () => _listen.pause(id) : null,
            ),
            button(
              'listenDebugNext',
              l10n.listenDebugNext,
              active ? () => _listen.next(id) : null,
            ),
          ],
        ),
      ],
    );
  }

  String _stateText(AppLocalizations l10n) {
    final phase = switch (_state.phase) {
      ListenPhase.inactive => l10n.listenDebugPhaseInactive,
      ListenPhase.awaitingPlan => l10n.listenDebugPhaseAwaitingPlan,
      ListenPhase.loading => l10n.listenDebugPhaseLoading,
      ListenPhase.playing => l10n.listenDebugPhasePlaying,
      ListenPhase.buffering => l10n.listenDebugPhaseBuffering,
      ListenPhase.paused => l10n.listenDebugPhasePaused,
      ListenPhase.blocked => switch (_state.blockReason) {
        ListenBlockReason.notOnDevice => l10n.listenDebugBlockedNotOnDevice,
        ListenBlockReason.noAudio => l10n.listenDebugBlockedNoAudio,
        ListenBlockReason.assetMissing => l10n.listenDebugBlockedMissing,
        ListenBlockReason.playbackFailed || null =>
          l10n.listenDebugBlockedFailed,
      },
    };
    if (!_state.isActive) return phase;
    return l10n.listenDebugStatus(
      phase,
      _state.round + 1,
      _state.position + 1,
      _name(l10n, _state.assetId),
    );
  }
}
