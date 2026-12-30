import 'package:waketok/domain/listen/listen_models.dart';

/// Listen mode playback (Cap 39–40 / ADR-082 / ADR-083).
///
/// Commands return false when [sessionId] is stale or the command cannot run
/// now. The real outcome is the state that follows.
abstract class ListenRepository {
  /// Never goes back to an older state.
  Stream<ListenState> get states;

  /// Activates Listen audio and waits for a plan. Throws [ListenEnterException]
  /// with [ListenEnterFailure.audioSession] when activation fails from inactive.
  Future<ListenState> arm(String fallbackTitle);

  /// Starts from the first item. From awaitingPlan keeps session id and
  /// wantsPlay. Without a prior arm, bumps session id and wants play.
  /// Throws [ListenEnterException].
  Future<ListenState> enter(ListenPlan plan);

  Future<ListenExitResult> exit(int sessionId, ListenExitMode mode);

  Future<bool> play(int sessionId);

  Future<bool> pause(int sessionId);

  Future<bool> next(int sessionId);

  Future<bool> previous(int sessionId);

  Future<bool> setRepeatOne(int sessionId, bool repeatOne);

  Future<bool> seek(int sessionId, int playToken, double seconds);

  /// Plays [assetId] in the current round. Same target does not restart.
  Future<bool> playAsset(int sessionId, String assetId);

  Future<ListenState> currentState();

  /// Actual order of the current round. Null when the answer does not belong
  /// to the latest session and round; ask again after the next state.
  Future<List<String>?> currentOrder(int sessionId);
}
