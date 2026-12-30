import 'package:waketok/domain/listen/listen_models.dart';

/// Listen mode playback (Cap 39 / ADR-082).
///
/// Commands return false when [sessionId] is stale or the command cannot run
/// now. The real outcome is the state that follows.
abstract class ListenRepository {
  /// Never goes back to an older state.
  Stream<ListenState> get states;

  /// Starts from the first item. While active, replaces the list.
  /// Throws [ListenEnterException].
  Future<ListenState> enter(ListenPlan plan);

  Future<void> exit(int sessionId);

  Future<bool> play(int sessionId);

  Future<bool> pause(int sessionId);

  Future<bool> next(int sessionId);

  Future<bool> previous(int sessionId);

  Future<bool> setRepeatOne(int sessionId, bool repeatOne);

  Future<bool> seek(int sessionId, int playToken, double seconds);

  Future<ListenState> currentState();

  /// Actual order of the current round. Null when the answer does not belong
  /// to the latest session and round; ask again after the next state.
  Future<List<String>?> currentOrder(int sessionId);
}
