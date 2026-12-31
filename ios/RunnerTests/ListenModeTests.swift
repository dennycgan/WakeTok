import AVFoundation
import Flutter
import MediaPlayer
import PhotosUI
import XCTest

@testable import Runner

// MARK: - Fakes

private struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

private final class FakeListenSessionAccess: WakeTokAudioSessionCategoryAccess,
  ListenAudioSessionAccess
{
  var category: AVAudioSession.Category
  var events: [String] = []
  var failActivation = false
  var failDeactivation = false
  /// When set, [setCategory] records whether this player was already muted.
  weak var observeMuteOnCategoryWrite: AVPlayer?

  init(category: AVAudioSession.Category = .soloAmbient) {
    self.category = category
  }

  func setCategory(_ category: AVAudioSession.Category) throws {
    if let player = observeMuteOnCategoryWrite {
      events.append(player.isMuted ? "muted-before-set" : "unmuted-before-set")
    }
    self.category = category
    events.append("set:\(category.rawValue)")
  }

  func setPlaybackCategory() throws {
    category = .playback
    events.append("playback")
  }

  func activate() throws {
    if failActivation { throw NSError(domain: "FakeListenSession", code: 1) }
    events.append("activate")
  }

  func deactivate() throws {
    events.append("deactivate")
    if failDeactivation { throw NSError(domain: "FakeListenSession", code: 2) }
  }
}

private final class FakeListenLoader: ListenAssetLoading {
  struct Request {
    let assetId: String
    let completion: (ListenAssetResult) -> Void
  }

  var requests: [Request] = []

  func load(
    assetId: String,
    completion: @escaping (ListenAssetResult) -> Void
  ) {
    requests.append(Request(assetId: assetId, completion: completion))
  }

  /// Answers the oldest open request and returns its asset id.
  @discardableResult
  func answer(_ result: ListenAssetResult) -> String? {
    guard !requests.isEmpty else { return nil }
    let request = requests.removeFirst()
    request.completion(result)
    return request.assetId
  }
}

private final class FakeRemoteCommand: ListenRemoteCommand {
  var isEnabled = false
  var added = 0
  var targets: Set<Int> = []

  func addTarget(
    handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
  ) -> Any {
    added += 1
    targets.insert(added)
    return added
  }

  func removeTarget(_ target: Any?) {
    if let target = target as? Int { targets.remove(target) }
  }
}

private final class SpyFlutterApi: ListenFlutterApiProtocol {
  var states: [ListenStateDto] = []

  func onListenStateChanged(
    state stateArg: ListenStateDto,
    completion: @escaping (Result<Void, PigeonError>) -> Void
  ) {
    states.append(stateArg)
  }
}

private final class SpyPlayer: AVPlayer {
  var playCount = 0
  var pauseCount = 0
  var rates: [Float] = []
  var seekCompletion: ((Bool) -> Void)?

  override func play() { playCount += 1 }
  override func pause() { pauseCount += 1 }
  override var rate: Float {
    get { 0 }
    set { rates.append(newValue) }
  }
  override func seek(
    to time: CMTime,
    completionHandler: @escaping @Sendable (Bool) -> Void
  ) {
    seekCompletion = completionHandler
  }
}

private final class ListenNullMessenger: NSObject, FlutterBinaryMessenger {
  func send(onChannel channel: String, message: Data?) {}

  func send(
    onChannel channel: String,
    message: Data?,
    binaryReply callback: FlutterBinaryReply? = nil
  ) {}

  func setMessageHandlerOnChannel(
    _ channel: String,
    binaryMessageHandler handler: FlutterBinaryMessageHandler? = nil
  ) -> FlutterBinaryMessengerConnection {
    0
  }

  func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {}
}

private func drainMainQueue() {
  let done = XCTestExpectation(description: "main queue")
  DispatchQueue.main.async { done.fulfill() }
  _ = XCTWaiter.wait(for: [done], timeout: 2)
}

private func errorCode(_ error: Error?) -> String? {
  (error as? PigeonError)?.code
}

// MARK: - Playlist

final class ListenPlaylistTests: XCTestCase {
  private func playlist(
    _ ids: [String],
    _ order: ListenOrderDto = .newest,
    repeatOne: Bool = false,
    seed: UInt64 = 1
  ) -> ListenPlaylist {
    ListenPlaylist(
      firstRoundIds: ids,
      order: order,
      repeatOne: repeatOne,
      generator: SeededGenerator(state: seed)
    )
  }

  func testNaturalAdvanceCrossesRoundsInEveryOrder() {
    for order in [ListenOrderDto.newest, .oldest, .shuffle] {
      var list = playlist(["a", "b", "c"], order)
      for expected in ["b", "c"] {
        XCTAssertEqual(list.peekAfterNaturalEnd().assetId, expected)
        list.advanceNaturally()
        XCTAssertEqual(list.current.assetId, expected)
        XCTAssertEqual(list.current.round, 0)
      }
      let upcoming = list.peekAfterNaturalEnd()
      list.advanceNaturally()
      XCTAssertEqual(list.current, upcoming)
      XCTAssertEqual(list.current.round, 1)
      XCTAssertEqual(list.current.position, 0)
      XCTAssertEqual(Set(list.roundIds), ["a", "b", "c"])
      if order != .shuffle { XCTAssertEqual(list.roundIds, ["a", "b", "c"]) }
    }
  }

  func testRepeatOneRepeatsOnNaturalEndButStepsOnNext() {
    var list = playlist(["a", "b"], repeatOne: true)
    let first = list.current
    XCTAssertEqual(list.peekAfterNaturalEnd(), first)
    list.advanceNaturally()
    XCTAssertEqual(list.current, first)

    list.stepNext()
    XCTAssertEqual(list.current.assetId, "b")
    XCTAssertEqual(list.peekAfterNaturalEnd().assetId, "b")
    list.stepNext()
    XCTAssertEqual(list.current, .init(assetId: "a", round: 1, position: 0))
  }

  func testPreviousOnFirstVideoStaysInRound() {
    var list = playlist(["a", "b"])
    list.stepNext()
    list.stepNext()
    XCTAssertEqual(list.current.round, 1)
    list.stepPrevious()
    XCTAssertEqual(list.current, .init(assetId: "a", round: 1, position: 0))
  }

  func testSingleVideo() {
    var sequential = playlist(["a"], .shuffle)
    sequential.advanceNaturally()
    XCTAssertEqual(sequential.current, .init(assetId: "a", round: 1, position: 0))
    sequential.stepNext()
    XCTAssertEqual(sequential.current.round, 2)

    var repeating = playlist(["a"], repeatOne: true)
    repeating.advanceNaturally()
    repeating.stepNext()
    repeating.stepPrevious()
    XCTAssertEqual(repeating.current, .init(assetId: "a", round: 0, position: 0))
  }

  func testShuffleNeverStartsWithPreviousRoundsLastVideo() {
    for seed in 0..<200 as Range<UInt64> {
      var list = playlist(["a", "b", "c"], .shuffle, seed: seed)
      for _ in 0..<5 {
        let last = list.roundIds.last
        for _ in 0..<3 { list.advanceNaturally() }
        XCTAssertNotEqual(list.roundIds.first, last)
        XCTAssertEqual(Set(list.roundIds), ["a", "b", "c"])
      }
    }
  }

  func testDecidedNextRoundIsNotReshuffled() {
    let ids = (0..<20).map(String.init)
    var list = playlist(ids, .shuffle)
    for _ in 0..<19 { list.stepNext() }
    let upcoming = list.peekAfterNaturalEnd()
    var untouched = list
    untouched.stepNext()

    list.stepPrevious()
    list.setRepeatOne(true)
    list.setRepeatOne(false)
    list.stepNext()
    XCTAssertEqual(list.peekAfterNaturalEnd(), upcoming)
    list.stepNext()
    XCTAssertEqual(list.roundIds, untouched.roundIds)
  }
}

// MARK: - Audio session

final class ListenAudioSessionTests: XCTestCase {
  private func makeSession(
    category: AVAudioSession.Category = .soloAmbient
  ) -> (WakeTokAudioSession, FakeListenSessionAccess) {
    let access = FakeListenSessionAccess(category: category)
    return (
      WakeTokAudioSession(categoryAccess: access, listenAccess: access), access
    )
  }

  func testEnterSuspendsBrowsePlaybackBeforeActivating() throws {
    let (session, access) = makeSession()
    session.suspendVideoForListen = {
      XCTAssertTrue(session.isListening)
      access.events.append("video")
    }
    session.suspendLiveForListen = { access.events.append("live") }
    try session.beginListen()
    XCTAssertEqual(access.events, ["video", "live", "playback", "activate"])
    XCTAssertTrue(session.isListening)
  }

  func testFailedActivationRestoresCategory() {
    let (session, access) = makeSession(category: .ambient)
    access.failActivation = true
    XCTAssertThrowsError(try session.beginListen())
    XCTAssertFalse(session.isListening)
    XCTAssertEqual(access.category, .ambient)
  }

  func testExitRestoresCategoryForLatestMute() throws {
    for muted in [true, false] {
      let (session, access) = makeSession()
      session.handleVideoMuteChange(muted: !muted) {}
      try session.beginListen()
      session.handleVideoMuteChange(muted: muted) {}
      access.events = []
      access.failDeactivation = true
      session.endListen()
      let expected: AVAudioSession.Category = muted ? .ambient : .soloAmbient
      XCTAssertEqual(access.events, ["set:\(expected.rawValue)"])
      XCTAssertFalse(session.isListening)
      XCTAssertFalse(access.events.contains("deactivate"))
    }
  }

  func testMuteAndVideoPlayDoNotWriteCategoryWhileListening() throws {
    let (session, access) = makeSession()
    session.videoIsPlaying = { true }
    var live: [Bool] = []
    session.applyLiveMute = { live.append($0) }
    try session.beginListen()
    access.events = []

    var applied: [Bool] = []
    session.handleVideoMuteChange(muted: true) { applied.append(true) }
    session.handleVideoMuteChange(muted: false) { applied.append(false) }
    session.handleLiveMuteChange(muted: true) { applied.append(true) }
    session.prepareForVideoPlay()

    XCTAssertEqual(access.events, [])
    XCTAssertEqual(access.category, .playback)
    XCTAssertEqual(applied, [true, false, true])
    XCTAssertEqual(live, [true, false])
    XCTAssertTrue(session.userMuted)
  }
}

// MARK: - Isolation

final class ListenIsolationTests: XCTestCase {
  private func makeSession() -> WakeTokAudioSession {
    let access = FakeListenSessionAccess()
    return WakeTokAudioSession(categoryAccess: access, listenAccess: access)
  }

  private func makeVideoHost(
    _ session: WakeTokAudioSession,
    _ player: AVPlayer?,
    atEnd: Bool = false
  ) -> PlaybackApiHost {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    host.debugSetRuntimeObserveContextForTests(
      planId: "p",
      currentAssetIdentifier: "v",
      feedIndex: 0,
      activeAssetId: player == nil ? nil : "v",
      activePlayer: player,
      activeItemDidPlayToEnd: atEnd
    )
    return host
  }

  func testLoadIsCancelledWhileListening() throws {
    let session = makeSession()
    let player = SpyPlayer()
    let host = makeVideoHost(session, player)
    try session.beginListen()
    var failure: Error?
    host.load(
      item: PlaybackItemDto(assetIdentifier: "v", feedIndex: 0, mediaKind: .video)
    ) { result in
      if case .failure(let error) = result { failure = error }
    }
    drainMainQueue()
    XCTAssertEqual(errorCode(failure), "operationCancelled")
    XCTAssertEqual(player.playCount, 0)
  }

  func testPlayAndRateDoNothingWhileListening() throws {
    let session = makeSession()
    let player = SpyPlayer()
    let host = makeVideoHost(session, player)
    try session.beginListen()
    XCTAssertEqual(player.pauseCount, 1)
    XCTAssertTrue(host.poolCountsForTests.active)

    try host.play()
    try host.playFromCurrentPosition()
    try host.setRate(rate: 1)
    drainMainQueue()
    XCTAssertEqual(player.playCount, 0)
    XCTAssertEqual(player.rates, [])

    session.endListen()
    try host.play()
    try host.setRate(rate: 1)
    drainMainQueue()
    XCTAssertEqual(player.playCount, 1)
    XCTAssertEqual(player.rates, [1])
  }

  func testSeekStartedBeforeListeningDoesNotPlay() throws {
    for listening in [false, true] {
      let session = makeSession()
      let player = SpyPlayer()
      let host = makeVideoHost(session, player, atEnd: true)
      try host.play()
      drainMainQueue()
      let completion = try XCTUnwrap(player.seekCompletion)
      if listening { try session.beginListen() }
      completion(true)
      drainMainQueue()
      XCTAssertEqual(player.playCount, listening ? 0 : 1)
    }
  }

  func testLiveEntryPointsDoNothingWhileListening() throws {
    let session = makeSession()
    let host = LivePhotoApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    let surface = LivePhotoSurfaceView(frame: .zero, assetId: "l", host: host)
    let view = try XCTUnwrap(surface.view() as? PHLivePhotoView)
    try session.beginListen()

    XCTAssertThrowsError(try host.requestLivePhoto(assetIdentifier: "l")) {
      XCTAssertEqual(errorCode($0), "operationCancelled")
    }
    // startPlayback applies the host's Mute value (off) before it plays, so
    // the view's own value shows whether it went ahead.
    view.isMuted = true
    try host.startPlayback()
    drainMainQueue()
    XCTAssertTrue(view.isMuted)

    session.endListen()
    try host.startPlayback()
    drainMainQueue()
    XCTAssertFalse(view.isMuted)
  }
}

// MARK: - Service

final class ListenModeServiceTests: XCTestCase {
  private var access: FakeListenSessionAccess!
  private var session: WakeTokAudioSession!
  private var loader: FakeListenLoader!
  private var command: FakeRemoteCommand!
  private var service: ListenModeService!
  private var states: [ListenStateDto] = []
  private var files: [URL] = []

  override func setUp() {
    super.setUp()
    access = FakeListenSessionAccess()
    session = WakeTokAudioSession(categoryAccess: access, listenAccess: access)
    loader = FakeListenLoader()
    command = FakeRemoteCommand()
    service = ListenModeService(
      audioSession: session,
      loader: loader,
      nowPlaying: ListenNowPlaying(
        commands: [.init(command: command) { _ in .toggle }],
        fileName: { $0 == "b" ? nil : "name-\($0)" }
      )
    )
    states = []
    service.onStateChange = { [weak self] in self?.states.append($0) }
  }

  override func tearDown() {
    service.exit(sessionId: service.state.sessionId, mode: .discard)
    service = nil
    files.forEach { try? FileManager.default.removeItem(at: $0) }
    files = []
    super.tearDown()
  }

  private func tone(seconds: Double = 30) throws -> ListenAssetResult {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("listen-\(UUID().uuidString).wav")
    files.append(url)
    let format = try XCTUnwrap(
      AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)
    )
    let count = AVAudioFrameCount(seconds * 8000)
    let buffer = try XCTUnwrap(
      AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)
    )
    buffer.frameLength = count
    let samples = try XCTUnwrap(buffer.floatChannelData)[0]
    for i in 0..<Int(count) { samples[i] = 0.01 * sinf(Float(i) * 0.3) }
    try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    return .ready(AVURLAsset(url: url), hasAudio: true)
  }

  private func enter(
    _ ids: [String] = ["a", "b", "c"],
    repeatOne: Bool = false
  ) throws -> Int64 {
    try service.enter(
      ListenPlanDto(
        orderedAssetIds: ids,
        order: .newest,
        repeatOne: repeatOne,
        fallbackTitle: "Video"
      )
    ).sessionId
  }

  private func waitFor(
    _ what: String,
    timeout: TimeInterval = 8,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
  ) {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
      guard Date() < deadline else {
        XCTFail("Timed out: \(what); \(service.state)", file: file, line: line)
        return
      }
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
  }

  private func settle(_ seconds: TimeInterval) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
  }

  private func post(_ name: Notification.Name, _ key: String, _ value: UInt) {
    NotificationCenter.default.post(name: name, object: nil, userInfo: [key: value])
    settle(0.05)
  }

  private var phase: ListenPhaseDto { service.state.phase }

  private var lockScreen: [String: Any]? {
    MPNowPlayingInfoCenter.default().nowPlayingInfo
  }

  private var lockScreenTitle: String? {
    lockScreen?[MPMediaItemPropertyTitle] as? String
  }

  private var lockScreenRate: Double? {
    lockScreen?[MPNowPlayingInfoPropertyPlaybackRate] as? Double
  }

  func testPlayingIsReportedOnlyOncePlayerPlays() throws {
    let id = try enter()
    XCTAssertEqual(phase, .loading)
    loader.answer(try tone())
    XCTAssertNotEqual(phase, .playing)
    waitFor("playing") { self.phase == .playing }
    waitFor("pushed") { self.states.last?.phase == .playing }
    XCTAssertTrue(service.pause(sessionId: id))
    XCTAssertEqual(phase, .paused)
    XCTAssertEqual(states.map(\.revision), states.map(\.revision).sorted())
    XCTAssertEqual(Set(states.map(\.revision)).count, states.count)
  }

  func testInvalidPlanThrowsAndKeepsPlayback() throws {
    XCTAssertThrowsError(try enter([]))
    XCTAssertFalse(session.isListening)
    _ = try enter()
    let before = service.state
    XCTAssertThrowsError(try enter(["a", "a"]))
    XCTAssertEqual(service.state, before)
  }

  func testFailedActivationOnEntryLeavesListenModeOff() {
    access.failActivation = true
    XCTAssertThrowsError(try enter())
    XCTAssertEqual(phase, .inactive)
    XCTAssertFalse(session.isListening)
    XCTAssertTrue(loader.requests.isEmpty)
    XCTAssertEqual(command.added, 0)
  }

  func testLockScreenFollowsTheSoundingVideo() throws {
    let id = try enter()
    XCTAssertEqual(lockScreenTitle, "name-a")
    XCTAssertEqual(lockScreenRate, 0)
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    XCTAssertEqual(lockScreenRate, 1)

    loader.requests = []
    XCTAssertEqual(service.handleRemote(.next), .success)
    XCTAssertEqual(phase, .loading)
    XCTAssertEqual(lockScreenTitle, "name-a")
    XCTAssertEqual(lockScreenRate, 1)
    XCTAssertTrue(service.pause(sessionId: id))
    XCTAssertEqual(lockScreenRate, 0)
    XCTAssertEqual(service.handleRemote(.toggle), .success)

    // "b" has no file name.
    loader.answer(try tone())
    XCTAssertEqual(lockScreenTitle, "Video")
    waitFor("playing b") { self.phase == .playing }
    XCTAssertEqual(service.handleRemote(.toggle), .success)
    XCTAssertEqual(phase, .paused)
    XCTAssertEqual(lockScreenRate, 0)
  }

  func testRemotePlayFailsWhenSessionCannotActivate() throws {
    let id = try enter()
    loader.answer(try tone())
    XCTAssertTrue(service.pause(sessionId: id))
    access.failActivation = true
    XCTAssertEqual(service.handleRemote(.play), .commandFailed)
    XCTAssertEqual(phase, .paused)
  }

  func testSeek() throws {
    let id = try enter()
    XCTAssertFalse(
      service.seek(sessionId: id, playToken: service.state.playToken, seconds: 5)
    )
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    let token = service.state.playToken
    XCTAssertFalse(service.seek(sessionId: id, playToken: token - 1, seconds: 20))
    XCTAssertFalse(service.seek(sessionId: id - 1, playToken: token, seconds: 20))
    settle(0.2)
    XCTAssertLessThan(service.state.positionSeconds, 10)

    states = []
    XCTAssertTrue(service.seek(sessionId: id, playToken: token, seconds: 20))
    waitFor("seek pushed") {
      self.states.contains { $0.positionSeconds >= 20 }
    }
    let elapsed =
      lockScreen?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double
    XCTAssertGreaterThanOrEqual(elapsed ?? 0, 20)

    loader.requests = []
    XCTAssertTrue(service.next(sessionId: id))
    XCTAssertEqual(phase, .loading)
    XCTAssertFalse(
      service.seek(sessionId: id, playToken: service.state.playToken, seconds: 5)
    )
    XCTAssertEqual(service.handleRemote(.seek(5)), .commandFailed)
  }

  func testApiHostErrorCodesAndStatePush() throws {
    let flutterApi = SpyFlutterApi()
    let host = ListenApiHost(service: service, flutterApi: flutterApi)
    func plan(_ ids: [String]) -> ListenPlanDto {
      ListenPlanDto(
        orderedAssetIds: ids, order: .newest, repeatOne: false,
        fallbackTitle: "Video"
      )
    }
    XCTAssertThrowsError(try host.enterListen(plan: plan([]))) {
      XCTAssertEqual(errorCode($0), "listenInvalidPlan")
    }
    access.failActivation = true
    XCTAssertThrowsError(try host.enterListen(plan: plan(["a"]))) {
      XCTAssertEqual(errorCode($0), "listenAudioSessionFailed")
    }
    access.failActivation = false
    let state = try host.enterListen(plan: plan(["a"]))
    XCTAssertEqual(flutterApi.states.last, state)
    XCTAssertEqual(try host.getListenState(), state)
  }

  func testStaleSessionAndRapidStepsUseLatestTargetOnly() throws {
    let id = try enter()
    XCTAssertFalse(service.next(sessionId: id - 1))
    XCTAssertFalse(service.play(sessionId: id + 1))
    XCTAssertEqual(service.state.position, 0)

    XCTAssertTrue(service.next(sessionId: id))
    XCTAssertTrue(service.next(sessionId: id))
    XCTAssertEqual(service.state.position, 2)
    XCTAssertEqual(loader.requests.map(\.assetId), ["a", "b", "c"])
    loader.answer(try tone())
    loader.answer(.blocked(.noAudio))
    XCTAssertEqual(phase, .loading)
    loader.answer(try tone())
    waitFor("playing c") { self.phase == .playing }
    XCTAssertEqual(service.state.assetId, "c")
  }

  func testDisconnectAndInterruptionKeepLateAssetSilent() throws {
    let triggers: [() -> Void] = [
      {
        self.post(
          AVAudioSession.routeChangeNotification,
          AVAudioSessionRouteChangeReasonKey,
          AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        )
      },
      {
        self.post(
          AVAudioSession.interruptionNotification,
          AVAudioSessionInterruptionTypeKey,
          AVAudioSession.InterruptionType.began.rawValue
        )
        self.post(
          AVAudioSession.interruptionNotification,
          AVAudioSessionInterruptionTypeKey,
          AVAudioSession.InterruptionType.ended.rawValue
        )
      },
    ]
    for trigger in triggers {
      loader.requests = []
      let id = try enter()
      trigger()
      loader.answer(try tone())
      settle(0.3)
      XCTAssertEqual(phase, .paused)
      XCTAssertTrue(service.play(sessionId: id))
      waitFor("playing after play") { self.phase == .playing }
      trigger()
      XCTAssertEqual(phase, .paused)
    }
  }

  func testEnterAndExitTwice() throws {
    for turn in 1...2 {
      loader.requests = []
      access.events = []
      let id = try enter()
      XCTAssertEqual(command.added, turn)
      XCTAssertEqual(command.targets.count, 1)
      XCTAssertTrue(command.isEnabled)
      loader.answer(try tone())
      waitFor("playing") { self.phase == .playing }
      service.exit(sessionId: id, mode: .discard)
      XCTAssertEqual(phase, .inactive)
      XCTAssertTrue(command.targets.isEmpty)
      XCTAssertTrue(command.isEnabled)
      XCTAssertNil(lockScreen)
      XCTAssertEqual(service.handleRemote(.play), .noActionableNowPlayingItem)
      XCTAssertNil(service.state.assetId)
      XCTAssertFalse(session.isListening)
      XCTAssertEqual(access.events.filter { $0 == "deactivate" }.count, 0)
      let requests = loader.requests.count
      XCTAssertFalse(service.play(sessionId: id))
      XCTAssertFalse(service.next(sessionId: id))
      loader.answer(try tone())
      service.exit(sessionId: id, mode: .discard)
      XCTAssertEqual(loader.requests.count, requests - 1)
      XCTAssertEqual(access.events.filter { $0 == "deactivate" }.count, 0)
      XCTAssertEqual(phase, .inactive)
    }
  }

  func testNaturalAdvanceAcrossRounds() throws {
    _ = try enter(["a", "b"])
    loader.answer(try tone(seconds: 1))
    XCTAssertEqual(loader.answer(try tone(seconds: 1)), "b")
    waitFor("b") { self.service.state.position == 1 && self.phase == .playing }
    XCTAssertEqual(loader.answer(try tone()), "a")
    waitFor("round 1") { self.service.state.round == 1 && self.phase == .playing }
    XCTAssertEqual(service.state.position, 0)
    XCTAssertFalse(states.contains { $0.phase == .paused })
  }

  func testRepeatOneReplaysAndChangingModeReplacesPreparedVideo() throws {
    // Prepare "b" before enter so setRepeatOne(false) does not spend wall
    // time encoding audio while "a" may already have ended.
    let next = try tone()
    let id = try enter(["a", "b"], repeatOne: true)
    loader.answer(try tone(seconds: 2))
    let token = service.state.playToken
    XCTAssertTrue(loader.requests.isEmpty)
    waitFor("replay") { self.service.state.playToken > token }
    XCTAssertEqual(service.state.position, 0)
    XCTAssertEqual(service.state.round, 0)

    XCTAssertTrue(service.setRepeatOne(sessionId: id, repeatOne: false))
    XCTAssertEqual(loader.answer(next), "b")
    waitFor("b") { self.service.state.assetId == "b" && self.phase == .playing }
  }

  func testUnplayableNextVideoBlocksOnlyWhenItsTurnComes() throws {
    for reason in [ListenBlockReasonDto.noAudio, .notOnDevice] {
      loader.requests = []
      let id = try enter(["a", "b"])
      loader.answer(try tone(seconds: 1))
      loader.answer(.blocked(reason))
      waitFor("playing a") { self.phase == .playing }
      XCTAssertEqual(service.state.position, 0)
      waitFor("blocked") { self.phase == .blocked }
      XCTAssertEqual(service.state.position, 1)
      XCTAssertEqual(service.state.blockReason, reason)

      XCTAssertTrue(service.play(sessionId: id))
      XCTAssertEqual(phase, .loading)
      XCTAssertEqual(loader.answer(try tone()), "b")
      waitFor("playing b") { self.phase == .playing }
      XCTAssertNil(service.state.blockReason)
    }
  }

  func testPreparedVideoThatFailedEarlyBlocksWhenItsTurnComes() throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("listen-\(UUID().uuidString).mp4")
    files.append(url)
    try Data("not a video".utf8).write(to: url)
    _ = try enter(["a", "b"])
    loader.answer(try tone(seconds: 2))
    XCTAssertEqual(loader.answer(.ready(AVURLAsset(url: url), hasAudio: true)), "b")
    waitFor("playing a") { self.phase == .playing }
    // The queue player drops the failed item, so "b" is loaded once more.
    waitFor("b again") { !self.loader.requests.isEmpty }
    XCTAssertEqual(loader.answer(.ready(AVURLAsset(url: url), hasAudio: true)), "b")
    waitFor("blocked") { self.phase == .blocked }
    XCTAssertEqual(service.state.position, 1)
    XCTAssertEqual(service.state.blockReason, .playbackFailed)
  }

  func testOldVideoEndingWhileWaitingKeepsTarget() throws {
    let id = try enter()
    loader.answer(try tone())
    XCTAssertEqual(loader.answer(try tone(seconds: 1.5)), "b")
    XCTAssertTrue(service.next(sessionId: id))
    XCTAssertEqual(loader.answer(try tone()), "c")
    waitFor("playing b") { self.phase == .playing }

    // "c" is prepared. It must not play when "b" ends before "a" is here.
    XCTAssertTrue(service.previous(sessionId: id))
    XCTAssertEqual(service.state.position, 0)
    settle(2.5)
    XCTAssertEqual(phase, .loading)
    XCTAssertEqual(service.state.position, 0)
    XCTAssertEqual(loader.answer(try tone()), "a")
    waitFor("playing a") { self.phase == .playing }
    XCTAssertEqual(service.state.assetId, "a")
    XCTAssertEqual(service.state.position, 0)
  }

  func testUnplayableTargetStopsOldVideo() throws {
    let id = try enter()
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    loader.requests = []
    XCTAssertTrue(service.next(sessionId: id))
    XCTAssertEqual(loader.answer(.blocked(.notOnDevice)), "b")
    XCTAssertEqual(phase, .blocked)
    XCTAssertEqual(service.state.blockReason, .notOnDevice)
    XCTAssertEqual(service.state.position, 1)
    settle(0.7)
    XCTAssertEqual(phase, .blocked)
    XCTAssertEqual(service.state.durationSeconds, 0)
  }

  func testReenteringReplacesListWithoutDeactivating() throws {
    let first = try enter()
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    let second = try enter(["x", "y"])
    XCTAssertEqual(second, first + 1)
    XCTAssertFalse(service.next(sessionId: first))
    // The answer for the old list's prepared "b" must be ignored.
    XCTAssertEqual(loader.answer(try tone()), "b")
    XCTAssertEqual(phase, .loading)
    XCTAssertEqual(loader.answer(try tone()), "x")
    waitFor("playing x") { self.phase == .playing }
    XCTAssertEqual(service.state.assetId, "x")
    XCTAssertEqual(service.state.position, 0)
    XCTAssertEqual(service.state.round, 0)
    XCTAssertFalse(access.events.contains("deactivate"))
    XCTAssertEqual(command.added, 1)
    XCTAssertEqual(command.targets.count, 1)
    XCTAssertEqual(
      service.roundOrder(sessionId: second)?.orderedAssetIds, ["x", "y"]
    )
    XCTAssertNil(service.roundOrder(sessionId: first))
  }

  func testFailedActivationWhileActiveStaysPaused() throws {
    _ = try enter()
    access.failActivation = true
    let id = try enter(["x"])
    loader.requests.removeFirst()
    loader.answer(try tone())
    XCTAssertEqual(phase, .paused)
    XCTAssertFalse(service.play(sessionId: id))
    XCTAssertTrue(session.isListening)
    access.failActivation = false
    XCTAssertTrue(service.play(sessionId: id))
    waitFor("playing") { self.phase == .playing }
  }

  func testMediaServicesResetBlocksUntilPlay() throws {
    let id = try enter()
    loader.answer(try tone())
    waitFor("playing") { self.phase == .playing }
    loader.requests = []
    NotificationCenter.default.post(
      name: AVAudioSession.mediaServicesWereResetNotification, object: nil
    )
    waitFor("blocked") { self.phase == .blocked }
    XCTAssertEqual(service.state.blockReason, .playbackFailed)
    XCTAssertTrue(service.play(sessionId: id))
    XCTAssertEqual(loader.answer(try tone()), "a")
    waitFor("playing again") { self.phase == .playing }
  }

  // MARK: - Cap 40.2

  func testArmKeepsCurrentItemAndRefusesSteps() throws {
    let id = try enter(["a", "b"])
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    XCTAssertEqual(service.state.assetId, "a")

    let armed = try service.arm(fallbackTitle: "Video")
    XCTAssertEqual(armed.sessionId, id + 1)
    XCTAssertEqual(armed.phase, .awaitingPlan)
    XCTAssertEqual(armed.assetId, "a")
    XCTAssertTrue(armed.wantsPlay)
    XCTAssertEqual(phase, .awaitingPlan)

    XCTAssertFalse(service.next(sessionId: armed.sessionId))
    XCTAssertFalse(service.previous(sessionId: armed.sessionId))
    XCTAssertFalse(service.playAsset(sessionId: armed.sessionId, assetId: "b"))
    XCTAssertFalse(service.setRepeatOne(sessionId: armed.sessionId, repeatOne: true))
    XCTAssertEqual(service.state.assetId, "a")
    XCTAssertFalse(access.events.contains("deactivate"))
  }

  func testAwaitingPlanPlayPauseToggleIntentOnly() throws {
    let armed = try service.arm(fallbackTitle: "Video")
    let id = armed.sessionId
    XCTAssertTrue(armed.wantsPlay)
    XCTAssertTrue(service.pause(sessionId: id))
    XCTAssertFalse(service.state.wantsPlay)
    XCTAssertEqual(phase, .awaitingPlan)
    XCTAssertTrue(service.play(sessionId: id))
    XCTAssertTrue(service.state.wantsPlay)
    XCTAssertEqual(
      service.handleRemote(.toggle),
      MPRemoteCommandHandlerStatus.success
    )
    XCTAssertFalse(service.state.wantsPlay)
  }

  func testEnterFromArmKeepsSessionIdAndWantsPlay() throws {
    let armed = try service.arm(fallbackTitle: "Video")
    let id = armed.sessionId
    XCTAssertTrue(service.pause(sessionId: id))
    XCTAssertFalse(service.state.wantsPlay)

    let entered = try service.enter(
      ListenPlanDto(
        orderedAssetIds: ["a", "b"],
        order: .newest,
        repeatOne: false,
        fallbackTitle: "Video"
      )
    )
    XCTAssertEqual(entered.sessionId, id)
    XCTAssertFalse(entered.wantsPlay)
    XCTAssertEqual(phase, .loading)
    loader.answer(try tone())
    settle(0.2)
    XCTAssertEqual(phase, .paused)
    XCTAssertFalse(service.state.wantsPlay)
  }

  func testExitWhileLoadingDoesNotHandOffAndReturnsTarget() throws {
    let id = try enter(["a", "b"])
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    XCTAssertTrue(service.next(sessionId: id))
    XCTAssertEqual(phase, .loading)
    XCTAssertEqual(service.state.assetId, "b")

    let result = service.exit(sessionId: id, mode: .continueAndHandoff)
    XCTAssertFalse(result.handedOff)
    XCTAssertEqual(result.assetId, "b")
    XCTAssertEqual(phase, .inactive)
    XCTAssertFalse(access.events.contains("deactivate"))
  }

  func testExitDiscardDoesNotHandOff() throws {
    let id = try enter(["a"])
    loader.answer(try tone())
    waitFor("playing") { self.phase == .playing }
    let result = service.exit(sessionId: id, mode: .discard)
    XCTAssertFalse(result.handedOff)
    XCTAssertEqual(result.assetId, "a")
    XCTAssertEqual(phase, .inactive)
    XCTAssertFalse(access.events.contains("deactivate"))
  }

  func testExitContinueHandsOffAndRebuildsQueue() throws {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    service.playbackHost = host
    let id = try enter(["a", "b"])
    loader.answer(try tone(seconds: 8))
    waitFor("playing a") { self.phase == .playing }
    waitFor("progress") {
      (self.service.surfacePlayer?.currentTime().seconds ?? 0) > 0.3
    }
    let handedBefore = try XCTUnwrap(service.surfacePlayer)
    let positionBefore = handedBefore.currentTime().seconds

    let result = service.exit(sessionId: id, mode: .continueAndHandoff)
    XCTAssertTrue(result.handedOff)
    XCTAssertEqual(result.assetId, "a")
    XCTAssertTrue(result.wantsPlay)
    XCTAssertEqual(phase, .inactive)
    XCTAssertFalse(session.isListening)
    XCTAssertFalse(access.events.contains("deactivate"))
    XCTAssertNil(service.surfacePlayer)
    drainMainQueue()
    let adopted = try XCTUnwrap(host.activePlayerForTests)
    XCTAssertTrue(adopted === handedBefore)
    XCTAssertGreaterThan(adopted.currentTime().seconds, 0.2)
    XCTAssertEqual(adopted.currentTime().seconds, positionBefore, accuracy: 0.25)
    XCTAssertEqual(adopted.timeControlStatus, .playing)
  }

  func testSilentVideoIsPlayableInForeground() throws {
    let toneResult = try tone(seconds: 1)
    guard case .ready(let asset, _) = toneResult else {
      return XCTFail("tone fixture")
    }
    _ = try enter(["silent"])
    loader.answer(.ready(asset, hasAudio: false))
    waitFor("playing silent") { self.phase == .playing }
    XCTAssertEqual(service.state.assetId, "silent")
    XCTAssertNil(service.state.blockReason)
    XCTAssertTrue(service.state.wantsPlay)
  }

  func testMuteAppliedBeforeCategoryOnExit() throws {
    session.handleVideoMuteChange(muted: true) {}
    let id = try enter(["a"])
    loader.answer(try tone())
    waitFor("playing") { self.phase == .playing }
    access.events = []
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    service.playbackHost = host
    host.listenModeService = service
    let listenPlayer = try XCTUnwrap(service.surfacePlayer)
    access.observeMuteOnCategoryWrite = listenPlayer
    let result = service.exit(sessionId: id, mode: .continueAndHandoff)
    XCTAssertTrue(result.handedOff)
    XCTAssertTrue(listenPlayer.isMuted)
    // Order: mute already on the player at the category write.
    XCTAssertEqual(
      access.events,
      [
        "muted-before-set",
        "set:\(AVAudioSession.Category.ambient.rawValue)",
      ]
    )
    XCTAssertFalse(access.events.contains("deactivate"))
  }

  func testPlayListenAssetJumpsInRound() throws {
    let id = try enter(["a", "b", "c"])
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    XCTAssertEqual(loader.answer(try tone()), "b") // prepared
    XCTAssertTrue(service.playAsset(sessionId: id, assetId: "c"))
    XCTAssertEqual(service.state.position, 2)
    XCTAssertEqual(phase, .loading)
    XCTAssertEqual(loader.answer(try tone()), "c")
    waitFor("playing c") { self.phase == .playing }
    XCTAssertEqual(service.state.assetId, "c")
    // Same target does not restart.
    let token = service.state.playToken
    XCTAssertTrue(service.playAsset(sessionId: id, assetId: "c"))
    XCTAssertEqual(service.state.playToken, token)
    XCTAssertFalse(service.playAsset(sessionId: id, assetId: "missing"))
  }

  func testBackgroundSilentPausesAndPlayFails() throws {
    let toneResult = try tone(seconds: 2)
    guard case .ready(let asset, _) = toneResult else {
      return XCTFail("tone fixture")
    }
    let id = try enter(["silent"])
    loader.answer(.ready(asset, hasAudio: false))
    waitFor("playing silent") { self.phase == .playing }
    NotificationCenter.default.post(
      name: UIApplication.didEnterBackgroundNotification, object: nil
    )
    settle(0.05)
    XCTAssertEqual(phase, .paused)
    XCTAssertFalse(service.state.wantsPlay)
    XCTAssertFalse(service.play(sessionId: id))
    XCTAssertEqual(phase, .paused)
    NotificationCenter.default.post(
      name: UIApplication.willEnterForegroundNotification, object: nil
    )
  }

  func testBindSurfaceAfterTrackChangeAttachesMatchingIdOnly() throws {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    host.listenModeService = service
    service.playbackHost = host
    service.onCurrentItemChanged = { [weak host] in
      host?.refreshListenSurfaceAttachment()
    }
    let id = try enter(["a", "b"])
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    XCTAssertEqual(loader.answer(try tone()), "b") // prepared

    let matching = PlaybackSurfaceView(frame: .zero, assetId: "a", host: host)
    XCTAssertTrue(matching.debugAttachedPlayer === service.surfacePlayer)

    XCTAssertTrue(service.next(sessionId: id))
    waitFor("playing b") { self.phase == .playing && self.service.state.assetId == "b" }

    // Sound changed first; a late bind of the new page still attaches.
    let late = PlaybackSurfaceView(frame: .zero, assetId: "b", host: host)
    XCTAssertTrue(late.debugAttachedPlayer === service.surfacePlayer)

    let mismatch = PlaybackSurfaceView(frame: .zero, assetId: "a", host: host)
    XCTAssertNil(mismatch.debugAttachedPlayer)
    _ = matching
  }

  func testListenReadyIdentityUsesListenAssetFeedIndexAndEpoch() throws {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    host.listenModeService = service
    service.playbackHost = host
    service.onCurrentItemChanged = { [weak host] in
      host?.refreshListenSurfaceAttachment()
    }
    _ = try enter(["a"])
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    try host.syncPlanPosition(assetIdentifier: "a", feedIndex: 3)
    let surface = PlaybackSurfaceView(frame: .zero, assetId: "a", host: host)
    let identity = try XCTUnwrap(host.debugSurfaceReadyIdentityForTests())
    XCTAssertEqual(identity.assetIdentifier, "a")
    XCTAssertEqual(identity.feedIndex, 3)
    XCTAssertEqual(identity.clearEpoch, Int64(host.clearEpochForTests))
    _ = surface
  }

  func testHandoffThenItemEndLoopsFromZero() throws {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    host.listenModeService = service
    service.playbackHost = host
    let id = try enter(["a"])
    loader.answer(try tone(seconds: 1.2))
    waitFor("playing a") { self.phase == .playing }
    let result = service.exit(sessionId: id, mode: .continueAndHandoff)
    XCTAssertTrue(result.handedOff)
    drainMainQueue()
    let handed = try XCTUnwrap(host.activePlayerForTests as? AVQueuePlayer)
    XCTAssertEqual(handed.actionAtItemEnd, .pause)
    // Must observe progress past the start before claiming a loop-back.
    waitFor("past 0.25s") {
      (host.activePlayerForTests?.currentTime().seconds ?? 0) > 0.25
    }
    waitFor("looped to start") {
      guard let player = host.activePlayerForTests else { return false }
      return player.currentTime().seconds < 0.2
        && player.timeControlStatus == .playing
    }
  }

  func testPauseAndHandoffReturnsWantsPlayFromBeforePause() throws {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    service.playbackHost = host
    let id = try enter(["a"])
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    XCTAssertTrue(service.state.wantsPlay)
    let result = service.exit(sessionId: id, mode: .pauseAndHandoff)
    XCTAssertTrue(result.handedOff)
    XCTAssertTrue(result.wantsPlay)
    drainMainQueue()
    XCTAssertEqual(host.activePlayerForTests?.timeControlStatus, .paused)
  }

  func testAwaitingPlanDisconnectThenEnterDoesNotAutoPlay() throws {
    let armed = try service.arm(fallbackTitle: "Video")
    let id = armed.sessionId
    XCTAssertTrue(armed.wantsPlay)
    post(
      AVAudioSession.routeChangeNotification,
      AVAudioSessionRouteChangeReasonKey,
      AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
    )
    XCTAssertFalse(service.state.wantsPlay)
    let entered = try service.enter(
      ListenPlanDto(
        orderedAssetIds: ["a"],
        order: .newest,
        repeatOne: false,
        fallbackTitle: "Video"
      )
    )
    XCTAssertEqual(entered.sessionId, id)
    XCTAssertFalse(entered.wantsPlay)
    loader.answer(try tone())
    settle(0.3)
    XCTAssertEqual(phase, .paused)
    XCTAssertFalse(service.state.wantsPlay)
  }

  func testAwaitingPlanWithPriorItemExitHandsOffPaused() throws {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    service.playbackHost = host
    let id = try enter(["a", "b"])
    loader.answer(try tone())
    waitFor("playing a") { self.phase == .playing }
    let armed = try service.arm(fallbackTitle: "Video")
    XCTAssertEqual(armed.phase, .awaitingPlan)
    XCTAssertEqual(armed.assetId, "a")
    let result = service.exit(
      sessionId: armed.sessionId,
      mode: .continueAndHandoff
    )
    XCTAssertTrue(result.handedOff)
    XCTAssertEqual(result.assetId, "a")
    XCTAssertFalse(result.wantsPlay)
    drainMainQueue()
    XCTAssertEqual(host.activePlayerForTests?.timeControlStatus, .paused)
    _ = id
  }

  func testPlayAssetOnBlockedCurrentReloads() throws {
    let id = try enter(["a"])
    loader.answer(.blocked(.notOnDevice))
    waitFor("blocked") { self.phase == .blocked }
    XCTAssertEqual(service.state.assetId, "a")
    XCTAssertTrue(service.playAsset(sessionId: id, assetId: "a"))
    XCTAssertEqual(phase, .loading)
    XCTAssertEqual(loader.answer(try tone()), "a")
    waitFor("playing a") { self.phase == .playing }
    XCTAssertNil(service.state.blockReason)
  }

  func testBrowseBindSurfaceRejectsMismatchedId() throws {
    let host = PlaybackApiHost(
      binaryMessenger: ListenNullMessenger(),
      audioSession: session
    )
    host.debugSetRuntimeObserveContextForTests(
      planId: "p",
      currentAssetIdentifier: "v1",
      feedIndex: 0,
      activeAssetId: "v1",
      activePlayer: AVPlayer(),
      activeItemDidPlayToEnd: false
    )
    XCTAssertFalse(session.isListening)
    let mismatch = PlaybackSurfaceView(frame: .zero, assetId: "other", host: host)
    XCTAssertNil(mismatch.debugAttachedPlayer)
    let match = PlaybackSurfaceView(frame: .zero, assetId: "v1", host: host)
    XCTAssertNotNil(match.debugAttachedPlayer)
  }
}
