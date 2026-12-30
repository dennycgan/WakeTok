/// Connects the Listen channel to [ListenModeService]. No product rules here.
final class ListenApiHost: ListenApi {
  private let service: ListenModeService

  init(service: ListenModeService, flutterApi: ListenFlutterApiProtocol) {
    self.service = service
    service.onStateChange = { state in
      flutterApi.onListenStateChanged(state: state) { _ in }
    }
  }

  func enterListen(plan: ListenPlanDto) throws -> ListenStateDto {
    do {
      return try service.enter(plan)
    } catch ListenEnterError.invalidPlan {
      throw PigeonError(
        code: "listenInvalidPlan",
        message: "The list is empty or has repeated ids",
        details: nil
      )
    } catch ListenEnterError.audioSession(let error) {
      throw PigeonError(
        code: "listenAudioSessionFailed",
        message: String(describing: error),
        details: nil
      )
    }
  }

  func exitListen(sessionId: Int64) throws {
    service.exit(sessionId: sessionId)
  }

  func playListen(sessionId: Int64) throws -> Bool {
    service.play(sessionId: sessionId)
  }

  func pauseListen(sessionId: Int64) throws -> Bool {
    service.pause(sessionId: sessionId)
  }

  func nextListen(sessionId: Int64) throws -> Bool {
    service.next(sessionId: sessionId)
  }

  func previousListen(sessionId: Int64) throws -> Bool {
    service.previous(sessionId: sessionId)
  }

  func setListenRepeatOne(sessionId: Int64, repeatOne: Bool) throws -> Bool {
    service.setRepeatOne(sessionId: sessionId, repeatOne: repeatOne)
  }

  func seekListen(sessionId: Int64, playToken: Int64, seconds: Double) throws -> Bool {
    service.seek(sessionId: sessionId, playToken: playToken, seconds: seconds)
  }

  func getListenState() throws -> ListenStateDto {
    service.state
  }

  func getListenOrder(sessionId: Int64) throws -> ListenRoundOrderDto? {
    service.roundOrder(sessionId: sessionId)
  }
}
