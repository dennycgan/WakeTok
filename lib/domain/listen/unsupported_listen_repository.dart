import 'package:waketok/domain/listen/listen_models.dart';
import 'package:waketok/domain/listen/listen_repository.dart';

/// Used where Listen mode is not available. Always inactive.
class UnsupportedListenRepository implements ListenRepository {
  const UnsupportedListenRepository();

  @override
  Stream<ListenState> get states => const Stream.empty();

  @override
  Future<ListenState> arm(String fallbackTitle) {
    throw UnsupportedError('Listen mode is not available');
  }

  @override
  Future<ListenState> enter(ListenPlan plan) {
    throw UnsupportedError('Listen mode is not available');
  }

  @override
  Future<ListenExitResult> exit(int sessionId, ListenExitMode mode) async {
    return ListenExitResult(
      sessionId: sessionId,
      positionSeconds: 0,
      wantsPlay: false,
      handedOff: false,
    );
  }

  @override
  Future<bool> play(int sessionId) async => false;

  @override
  Future<bool> pause(int sessionId) async => false;

  @override
  Future<bool> next(int sessionId) async => false;

  @override
  Future<bool> previous(int sessionId) async => false;

  @override
  Future<bool> setRepeatOne(int sessionId, bool repeatOne) async => false;

  @override
  Future<bool> seek(int sessionId, int playToken, double seconds) async =>
      false;

  @override
  Future<bool> playAsset(int sessionId, String assetId) async => false;

  @override
  Future<ListenState> currentState() async => ListenState.inactive;

  @override
  Future<List<String>?> currentOrder(int sessionId) async => null;
}
