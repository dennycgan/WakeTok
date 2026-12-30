import AVFoundation
import MediaPlayer
import UIKit

enum ListenEnterError: Error {
  /// The list is empty or has repeated ids.
  case invalidPlan
  case audioSession(Error)
}

/// The only owner of Listen mode playback: one queue player holding the
/// current item and at most one prepared item. Main thread only.
///
/// Lives as long as the app; entering and leaving only change its state.
final class ListenModeService {
  /// A queued item together with the id it was made for.
  private struct Slot {
    let assetId: String
    let item: AVPlayerItem
    let hasAudio: Bool
  }

  /// Longer than the pause AVPlayer reports by itself during a track change
  /// (up to 143 ms on device).
  private static let externalPauseDelay: TimeInterval = 0.5

  var onStateChange: ((ListenStateDto) -> Void)?
  /// Cap 40: Host re-evaluates surface attach when the sounding item changes.
  var onCurrentItemChanged: (() -> Void)?
  /// Cap 40: set by AppDelegate for player handoff.
  weak var playbackHost: PlaybackApiHost?

  private let audioSession: WakeTokAudioSession
  private let loader: ListenAssetLoading
  private let nowPlaying: ListenNowPlaying

  private var player = AVQueuePlayer()
  private var playerNeedsRebuild = false

  /// nil while Listen mode is off (and not awaiting a plan).
  private var playlist: ListenPlaylist?
  /// Cap 40: armed, waiting for enterListen with the first-round list.
  private var awaitingPlan = false
  private var sessionId: Int64 = 0
  private var playToken: Int64 = 0
  private var prepareToken: Int64 = 0
  private var revision: Int64 = 0
  private var lastPublished: ListenStateDto?

  private var wantsPlay = false
  /// The playlist already stands at the target, but its asset is not here
  /// yet. [playing] may still hold the previous video.
  private var isLoading = false
  private var blockReason: ListenBlockReasonDto?

  /// Cap 40: surface attach while Listen mode owns the picture, including
  /// awaitingPlan (the paused current item stays on screen).
  var surfacePlayer: AVQueuePlayer? {
    audioSession.isListening ? player : nil
  }

  var surfaceAssetId: String? { playing?.assetId }

  func currentItemAsset() -> AVAsset? { playing?.item.asset }

  private var isSessionActive: Bool { awaitingPlan || playlist != nil }

  /// Tests latch [isInBackground]; production also reads the app state.
  private var appIsInBackground: Bool {
    isInBackground || UIApplication.shared.applicationState == .background
  }

  private var playing: Slot?
  private var prepared: Slot?
  /// Why the following video cannot play. Reported only when its turn comes.
  private var preparedProblem: ListenBlockReasonDto?

  private var externalPauseCheck: DispatchWorkItem?
  private var backgroundTask = UIBackgroundTaskIdentifier.invalid
  #if DEBUG || WAKETOK_PROBE
    private var backgroundProbeWork: DispatchWorkItem?
  #endif

  private var playerObservations: [NSKeyValueObservation] = []
  private var itemObservation: NSKeyValueObservation?
  private var notificationTokens: [NSObjectProtocol] = []
  /// Latched from lifecycle notifications so tests can simulate background.
  private var isInBackground = false

  init(
    audioSession: WakeTokAudioSession,
    loader: ListenAssetLoading = ListenAssetLoader(),
    nowPlaying: ListenNowPlaying = ListenNowPlaying()
  ) {
    self.audioSession = audioSession
    self.loader = loader
    self.nowPlaying = nowPlaying
    nowPlaying.onAction = { [weak self] action in
      self?.handleRemote(action) ?? .noActionableNowPlayingItem
    }
    configurePlayer()
    observeSystem()
  }

  deinit {
    notificationTokens.forEach(NotificationCenter.default.removeObserver)
  }

  // MARK: - Commands

  /// Cap 40: activate Listen audio and wait for the first-round list.
  func arm(fallbackTitle: String) throws -> ListenStateDto {
    // Adopt a natural advance before dropping the prepared item.
    if !awaitingPlan { syncCurrentItem() }
    if !isSessionActive {
      do {
        try audioSession.beginListen()
        log("session active (arm)")
      } catch {
        log("session activation FAILED \(error)")
        throw ListenEnterError.audioSession(error)
      }
      if nowPlaying.start(fallbackTitle: fallbackTitle) {
        log("commands registered")
      }
    } else if nowPlaying.start(fallbackTitle: fallbackTitle) {
      log("commands registered")
    }
    sessionId += 1
    awaitingPlan = true
    wantsPlay = true
    isLoading = false
    blockReason = nil
    playToken += 1
    clearPrepared()
    player.pause()
    cancelExternalPauseCheck()
    beginBackgroundTime()
    log("arm")
    publish()
    return state
  }

  /// While active this replaces the list and keeps the audio session active.
  /// From awaitingPlan keeps sessionId and wantsPlay (Cap 40).
  /// Throws [ListenEnterError] and changes nothing when it cannot start.
  func enter(_ plan: ListenPlanDto) throws -> ListenStateDto {
    let ids = plan.orderedAssetIds
    guard !ids.isEmpty, Set(ids).count == ids.count else {
      throw ListenEnterError.invalidPlan
    }
    let fromArm = awaitingPlan
    if fromArm {
      awaitingPlan = false
      endBackgroundTime()
    } else if playlist == nil {
      do {
        try audioSession.beginListen()
        log("session active")
      } catch {
        log("session activation FAILED \(error)")
        throw ListenEnterError.audioSession(error)
      }
      sessionId += 1
      wantsPlay = true
      if nowPlaying.start(fallbackTitle: plan.fallbackTitle) {
        log("commands registered")
      }
    } else {
      sessionId += 1
      wantsPlay = true
    }
    clearQueue()
    playlist = ListenPlaylist(
      firstRoundIds: ids,
      order: plan.order,
      repeatOne: plan.repeatOne
    )
    log(
      "enter count=\(ids.count) order=\(plan.order) repeatOne=\(plan.repeatOne) "
        + "fromArm=\(fromArm)"
    )
    startTarget(assetAtHand: nil)
    return state
  }

  /// Cap 40: exit with mode. Stale session returns empty ids / no handoff.
  @discardableResult
  func exit(sessionId: Int64, mode: ListenExitModeDto) -> ListenExitResultDto {
    guard accepts(sessionId) else {
      return ListenExitResultDto(
        sessionId: sessionId,
        assetId: nil,
        positionSeconds: 0,
        wantsPlay: false,
        handedOff: false
      )
    }
    // Adopt a natural advance before reading the sounding item for handoff.
    if !awaitingPlan { syncCurrentItem() }
    log("exit mode=\(mode)")

    if mode == .pauseAndHandoff {
      player.pause()
      cancelExternalPauseCheck()
    }

    let wasLoading = isLoading
    let wasAwaiting = awaitingPlan
    let targetId = playlist?.current.assetId
    let sounding = playing
    let positionSeconds = Self.seconds(sounding?.item.currentTime())

    // §3.3: decide landing, wantsPlay, and whether a handoff is allowed.
    let assetId: String?
    let position: Double
    let returnedWantsPlay: Bool
    var canHandOff: Bool
    if wasAwaiting, let sounding {
      assetId = sounding.assetId
      position = positionSeconds
      returnedWantsPlay = false
      canHandOff = mode != .discard
    } else if wasAwaiting {
      assetId = targetId
      position = 0
      returnedWantsPlay = wantsPlay
      canHandOff = false
    } else if wasLoading || blockReason != nil {
      assetId = targetId
      position = 0
      returnedWantsPlay = wantsPlay
      canHandOff = false
    } else if let sounding, player.currentItem != nil {
      assetId = sounding.assetId
      position = positionSeconds
      returnedWantsPlay = wantsPlay
      canHandOff = mode != .discard
    } else {
      assetId = targetId
      position = 0
      returnedWantsPlay = wantsPlay
      canHandOff = false
    }
    // No Host to adopt → discard (still return landing ids / wantsPlay).
    if canHandOff, let host = playbackHost, let assetId {
      return finishExitHandingOff(
        host: host,
        sessionId: sessionId,
        assetId: assetId,
        positionSeconds: position,
        wantsPlay: returnedWantsPlay
      )
    }
    let result = ListenExitResultDto(
      sessionId: sessionId,
      assetId: assetId,
      positionSeconds: position,
      wantsPlay: returnedWantsPlay,
      handedOff: false
    )
    finishExitDiscardingPlayer()
    return result
  }

  private func finishExitDiscardingPlayer() {
    clearQueue()
    nowPlaying.stop()
    log("commands removed")
    playToken += 1
    playlist = nil
    awaitingPlan = false
    wantsPlay = false
    isLoading = false
    blockReason = nil
    endBackgroundTime()
    tearPlayerObservations()
    player = AVQueuePlayer()
    configurePlayer()
    audioSession.endListen()
    publish()
    onCurrentItemChanged?()
  }

  private func finishExitHandingOff(
    host: PlaybackApiHost,
    sessionId: Int64,
    assetId: String,
    positionSeconds: Double,
    wantsPlay returnedWantsPlay: Bool
  ) -> ListenExitResultDto {
    if awaitingPlan { player.pause() }
    clearPrepared()
    player.actionAtItemEnd = .pause
    player.audiovisualBackgroundPlaybackPolicy = .automatic
    host.applyHandoffMute(to: player)
    nowPlaying.stop()
    log("commands removed")
    tearPlayerObservations()
    let handed = player
    player = AVQueuePlayer()
    configurePlayer()
    playToken += 1
    playlist = nil
    awaitingPlan = false
    self.wantsPlay = false
    isLoading = false
    blockReason = nil
    playing = nil
    endBackgroundTime()
    // Category restore after mute; do not deactivate.
    audioSession.endListen()
    host.adoptQueuePlayer(handed, assetId: assetId)
    publish()
    onCurrentItemChanged?()
    return ListenExitResultDto(
      sessionId: sessionId,
      assetId: assetId,
      positionSeconds: positionSeconds,
      wantsPlay: returnedWantsPlay,
      handedOff: true
    )
  }

  private func tearPlayerObservations() {
    playerObservations = []
    itemObservation = nil
  }

  /// The commands return false when they are stale or cannot run now.
  func play(sessionId: Int64) -> Bool {
    guard accepts(sessionId) else { return false }
    if awaitingPlan {
      wantsPlay = true
      publish()
      return true
    }
    syncCurrentItem()
    if appIsInBackground, playing?.hasAudio == false {
      return false
    }
    wantsPlay = true
    if blockReason != nil {
      startTarget(assetAtHand: nil)
    } else if isLoading {
      // Earlier background time may be gone; this wake-up needs its own.
      beginBackgroundTime()
    } else {
      startPlayer()
    }
    publish()
    return wantsPlay
  }

  func pause(sessionId: Int64) -> Bool {
    guard accepts(sessionId) else { return false }
    stopWantingToPlay()
    return true
  }

  func next(sessionId: Int64) -> Bool {
    guard !awaitingPlan else { return false }
    return step(sessionId) { $0.stepNext() }
  }

  func previous(sessionId: Int64) -> Bool {
    guard !awaitingPlan else { return false }
    return step(sessionId) { $0.stepPrevious() }
  }

  func setRepeatOne(sessionId: Int64, repeatOne: Bool) -> Bool {
    guard accepts(sessionId), !awaitingPlan else { return false }
    syncCurrentItem()
    guard playlist?.repeatOne != repeatOne else { return true }
    playlist?.setRepeatOne(repeatOne)
    clearPrepared()
    if !isLoading, blockReason == nil { prepareFollowing() }
    publish()
    return true
  }

  /// Cap 40: play an id in the current round. Same target does not restart.
  func playAsset(sessionId: Int64, assetId: String) -> Bool {
    guard accepts(sessionId), !awaitingPlan else { return false }
    syncCurrentItem()
    guard var list = playlist else { return false }
    guard list.roundIds.contains(assetId) else { return false }
    if list.current.assetId == assetId {
      // Same target: reuse play() so a blocked item retries load.
      return play(sessionId: sessionId)
    }
    let atHand = [playing, prepared].compactMap { $0 }
    clearPrepared()
    guard list.jumpToInCurrentRound(assetId) else { return false }
    playlist = list
    wantsPlay = true
    startTarget(
      assetAtHand: atHand.first { $0.assetId == assetId }.map {
        ($0.item.asset, $0.hasAudio)
      }
    )
    return wantsPlay
  }

  /// Refused while loading or awaitingPlan.
  func seek(sessionId: Int64, playToken: Int64, seconds: Double) -> Bool {
    guard accepts(sessionId), !awaitingPlan else { return false }
    syncCurrentItem()
    // AVPlayerItem raises an exception when it seeks before it is ready.
    guard playToken == self.playToken, !isLoading, seconds.isFinite,
      let item = playing?.item, item.status == .readyToPlay
    else { return false }
    item.seek(
      to: CMTime(seconds: max(0, seconds), preferredTimescale: 600),
      toleranceBefore: .zero,
      toleranceAfter: .zero
    ) { [weak self] _ in
      DispatchQueue.main.async {
        guard let self, self.playing?.item === item else { return }
        self.publish(positionChanged: true)
      }
    }
    return true
  }

  func handleRemote(_ action: ListenNowPlaying.Action) -> MPRemoteCommandHandlerStatus {
    guard isSessionActive else {
      log("remote \(action) while inactive")
      return .noActionableNowPlayingItem
    }
    if !awaitingPlan { syncCurrentItem() }
    let done: Bool
    switch action {
    case .play: done = play(sessionId: sessionId)
    case .pause: done = pause(sessionId: sessionId)
    case .toggle:
      done = wantsPlay ? pause(sessionId: sessionId) : play(sessionId: sessionId)
    case .next: done = next(sessionId: sessionId)
    case .previous: done = previous(sessionId: sessionId)
    case .seek(let seconds):
      done = seek(sessionId: sessionId, playToken: playToken, seconds: seconds)
    }
    log("remote \(action) done=\(done)")
    return done ? .success : .commandFailed
  }

  // MARK: - State

  var state: ListenStateDto {
    let entry = playlist?.current
    let item = isLoading || awaitingPlan ? (awaitingPlan ? playing?.item : nil) : playing?.item
    let assetId: String?
    if awaitingPlan {
      assetId = playing?.assetId
    } else {
      assetId = entry?.assetId
    }
    return ListenStateDto(
      sessionId: sessionId,
      revision: revision,
      phase: phase,
      blockReason: blockReason,
      round: Int64(entry?.round ?? 0),
      position: Int64(entry?.position ?? 0),
      playToken: playToken,
      assetId: assetId,
      positionSeconds: Self.seconds(
        awaitingPlan ? playing?.item.currentTime() : item?.currentTime()
      ),
      durationSeconds: Self.seconds(
        awaitingPlan ? playing?.item.duration : item?.duration
      ),
      repeatOne: playlist?.repeatOne ?? false,
      wantsPlay: wantsPlay
    )
  }

  func roundOrder(sessionId: Int64) -> ListenRoundOrderDto? {
    guard accepts(sessionId), let playlist else { return nil }
    return ListenRoundOrderDto(
      sessionId: sessionId,
      round: Int64(playlist.current.round),
      orderedAssetIds: playlist.roundIds
    )
  }

  private var phase: ListenPhaseDto {
    if !isSessionActive { return .inactive }
    if awaitingPlan { return .awaitingPlan }
    if blockReason != nil { return .blocked }
    if isLoading { return .loading }
    if player.timeControlStatus == .playing { return .playing }
    return wantsPlay ? .buffering : .paused
  }

  /// Playback time runs on by itself, so it alone is not a state change.
  private func publish(positionChanged: Bool = false) {
    updateNowPlaying()
    var comparable = state
    comparable.revision = 0
    comparable.positionSeconds = 0
    guard positionChanged || comparable != lastPublished else { return }
    lastPublished = comparable
    revision += 1
    log("state")
    onStateChange?(state)
  }

  /// Follows the sound: while loading, the previous video stays on the Lock
  /// Screen. With nothing in the player, the awaited video is shown.
  private func updateNowPlaying() {
    if awaitingPlan {
      // Mid-listen reset: keep the old title and progress at rate 0.
      // First enter: fallback title already registered; no current item.
      guard let playing else {
        nowPlaying.update(assetId: nil, elapsed: 0, duration: 0, rate: 0)
        return
      }
      nowPlaying.update(
        assetId: playing.assetId,
        elapsed: Self.seconds(playing.item.currentTime()),
        duration: Self.seconds(playing.item.duration),
        rate: 0
      )
      return
    }
    guard let target = playlist?.current.assetId else { return }
    // Buffering counts as running, or the button would flash at each change.
    let running =
      playing != nil
      && (player.timeControlStatus != .paused || (wantsPlay && !isLoading))
    nowPlaying.update(
      assetId: playing?.assetId ?? target,
      elapsed: Self.seconds(playing?.item.currentTime()),
      duration: Self.seconds(playing?.item.duration),
      rate: running ? 1 : 0
    )
  }

  private static func seconds(_ time: CMTime?) -> Double {
    guard let time, time.isNumeric else { return 0 }
    return time.seconds
  }

  private func accepts(_ sessionId: Int64) -> Bool {
    isSessionActive && sessionId == self.sessionId
  }

  // MARK: - Changing videos

  private func step(
    _ sessionId: Int64,
    _ move: (inout ListenPlaylist) -> Void
  ) -> Bool {
    guard accepts(sessionId), !awaitingPlan else { return false }
    syncCurrentItem()
    guard var list = playlist else { return false }
    let atHand = [playing, prepared].compactMap { $0 }
    // Before waiting for the target: the old video may end meanwhile and
    // would advance into the old prepared item.
    clearPrepared()
    move(&list)
    playlist = list
    wantsPlay = true
    startTarget(
      assetAtHand: atHand.first { $0.assetId == list.current.assetId }.map {
        ($0.item.asset, $0.hasAudio)
      }
    )
    return wantsPlay
  }

  /// Makes the playlist's current video the target. The previous video keeps
  /// playing until the target's asset is here.
  private func startTarget(assetAtHand: (AVAsset, Bool)?) {
    guard let assetId = playlist?.current.assetId else { return }
    playToken += 1
    blockReason = nil
    cancelExternalPauseCheck()
    if playerNeedsRebuild {
      playerNeedsRebuild = false
      tearPlayerObservations()
      player = AVQueuePlayer()
      configurePlayer()
    }
    if let (asset, hasAudio) = assetAtHand {
      install(asset, assetId: assetId, hasAudio: hasAudio)
      return
    }
    isLoading = true
    beginBackgroundTime()
    publish()
    let session = sessionId
    let token = playToken
    loader.load(assetId: assetId) { [weak self] result in
      guard let self, self.sessionId == session, self.playToken == token else {
        return
      }
      self.log("asset \(assetId.prefix(8)) \(result.summary)")
      switch result {
      case .ready(let asset, let hasAudio):
        self.install(asset, assetId: assetId, hasAudio: hasAudio)
      case .blocked(let reason):
        self.block(reason)
      }
    }
  }

  /// `replaceCurrentItem` is not used: in the background it can report
  /// playing without sound (ADR-006).
  private func install(_ asset: AVAsset, assetId: String, hasAudio: Bool) {
    let item = AVPlayerItem(asset: asset)
    let outgoing = player.currentItem
    guard player.canInsert(item, after: outgoing) else {
      block(.playbackFailed)
      return
    }
    player.insert(item, after: outgoing)
    // In an empty queue the target is already current; advancing would drop
    // it. The same holds if the old video ended just now.
    if let outgoing, player.currentItem === outgoing {
      player.advanceToNextItem()
    }
    isLoading = false
    setPlaying(Slot(assetId: assetId, item: item, hasAudio: hasAudio))
    log("changed advanced=\(outgoing != nil) hasAudio=\(hasAudio)")
    if appIsInBackground, !hasAudio {
      stopWantingToPlay()
    } else if wantsPlay {
      startPlayer()
    }
    prepareFollowing()
    publish()
  }

  private func startPlayer() {
    do {
      try audioSession.activateForListen()
      log("session active")
    } catch {
      log("session activation FAILED \(error)")
      NSLog("WakeTok Listen: activation failed: %@", String(describing: error))
      wantsPlay = false
      player.pause()
      return
    }
    player.play()
  }

  private func block(_ reason: ListenBlockReasonDto) {
    clearQueue()
    isLoading = false
    wantsPlay = false
    blockReason = reason
    endBackgroundTime()
    publish()
  }

  private func clearQueue() {
    clearPrepared()
    cancelExternalPauseCheck()
    player.pause()
    player.removeAllItems()
    setPlaying(nil)
  }

  private func setPlaying(_ slot: Slot?) {
    let previousId = playing?.assetId
    playing = slot
    // A prepared item may have failed before its turn and never change again.
    itemObservation = slot?.item.observe(\.status, options: [.initial, .new]) {
      [weak self] _, _ in
      DispatchQueue.main.async { self?.playerDidChange() }
    }
    if previousId != slot?.assetId {
      onCurrentItemChanged?()
    }
  }

  // MARK: - Prepared item

  private func prepareFollowing() {
    guard let playing, let entry = playlist?.peekAfterNaturalEnd() else { return }
    if entry.assetId == playing.assetId {
      queuePrepared(playing.item.asset, assetId: entry.assetId, hasAudio: playing.hasAudio)
      return
    }
    // Playback may end before the next asset is here, and an app without
    // sound is suspended.
    beginBackgroundTime()
    let session = sessionId
    let token = prepareToken
    loader.load(assetId: entry.assetId) { [weak self] result in
      guard let self else { return }
      // The current video may have just ended; that makes this one the target
      // and changes the token.
      self.syncCurrentItem()
      guard self.sessionId == session, self.prepareToken == token else { return }
      self.log("next asset \(entry.assetId.prefix(8)) \(result.summary)")
      switch result {
      case .ready(let asset, let hasAudio):
        self.queuePrepared(asset, assetId: entry.assetId, hasAudio: hasAudio)
      case .blocked(let reason):
        self.preparedProblem = reason
        self.endBackgroundTime()
      }
    }
  }

  /// Placed after the current item itself: `player.currentItem` is not
  /// documented to be up to date right after an advance.
  private func queuePrepared(_ asset: AVAsset, assetId: String, hasAudio: Bool) {
    guard let playing else { return }
    let item = AVPlayerItem(asset: asset)
    // When refused, the video is loaded again once its turn comes.
    if player.canInsert(item, after: playing.item) {
      player.insert(item, after: playing.item)
      prepared = Slot(assetId: assetId, item: item, hasAudio: hasAudio)
    }
    endBackgroundTime()
  }

  private func clearPrepared() {
    prepareToken += 1
    preparedProblem = nil
    if let prepared { player.remove(prepared.item) }
    prepared = nil
  }

  // MARK: - Following the player

  /// Adopts a natural advance. Commands call this first, because the player
  /// may have advanced before its notification arrived.
  private func syncCurrentItem() {
    guard playlist != nil, !awaitingPlan, let playing else { return }
    if !isLoading, playing.item.status == .failed {
      block(.playbackFailed)
      return
    }
    let current = player.currentItem
    if current === playing.item { return }
    if let prepared, current === prepared.item {
      playlist?.advanceNaturally()
      playToken += 1
      self.prepared = nil
      clearPrepared()
      cancelExternalPauseCheck()
      setPlaying(prepared)
      log("advanced by itself")
      if appIsInBackground, !prepared.hasAudio {
        stopWantingToPlay()
      } else {
        prepareFollowing()
      }
      publish()
      return
    }
    guard current == nil, player.items().isEmpty else { return }
    setPlaying(nil)
    log("queue empty")
    // The playlist already stands at the awaited target.
    if isLoading { return }
    let problem = preparedProblem
    clearPrepared()
    playlist?.advanceNaturally()
    if let problem {
      playToken += 1
      block(problem)
    } else {
      startTarget(assetAtHand: nil)
    }
  }

  private func playerDidChange() {
    guard isSessionActive else { return }
    if awaitingPlan {
      publish()
      return
    }
    syncCurrentItem()
    updateExternalPauseCheck()
    publish()
  }

  /// Another app can take the sound without any notification. The player then
  /// stays paused although playback is wanted.
  private var looksPausedFromOutside: Bool {
    wantsPlay && !isLoading && playing?.item.status == .readyToPlay
      && player.rate == 0
  }

  private func updateExternalPauseCheck() {
    guard looksPausedFromOutside else {
      cancelExternalPauseCheck()
      return
    }
    guard externalPauseCheck == nil else { return }
    let check = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.externalPauseCheck = nil
      if self.looksPausedFromOutside { self.stopWantingToPlay() }
    }
    externalPauseCheck = check
    DispatchQueue.main.asyncAfter(
      deadline: .now() + Self.externalPauseDelay,
      execute: check
    )
  }

  private func cancelExternalPauseCheck() {
    externalPauseCheck?.cancel()
    externalPauseCheck = nil
  }

  /// Nothing but a play, next or previous command sets [wantsPlay] again, so
  /// an asset that arrives later cannot start sound.
  private func stopWantingToPlay() {
    wantsPlay = false
    player.pause()
    cancelExternalPauseCheck()
    syncCurrentItem()
    publish()
  }

  // MARK: - Observers

  private func configurePlayer() {
    player.actionAtItemEnd = .advance
    player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    playerObservations = [
      player.observe(\.currentItem, options: [.new]) { [weak self] _, _ in
        DispatchQueue.main.async { self?.playerDidChange() }
      },
      player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
        DispatchQueue.main.async { self?.playerDidChange() }
      },
    ]
  }

  private func observeSystem() {
    on(AVAudioSession.routeChangeNotification) { service, note in
      let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
      if service.isSessionActive {
        service.log("route change reason=\(reason.map(String.init) ?? "?")")
      }
      guard service.isSessionActive,
        reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
      else { return }
      service.stopWantingToPlay()
      service.endBackgroundTime()
    }
    // The end of an interruption is ignored: only the user resumes playback.
    on(AVAudioSession.interruptionNotification) { service, note in
      let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      let reason = note.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt
      if service.isSessionActive {
        service.log(
          "interruption type=\(type.map(String.init) ?? "?") "
            + "reason=\(reason.map(String.init) ?? "?")"
        )
      }
      guard service.isSessionActive,
        type == AVAudioSession.InterruptionType.began.rawValue
      else { return }
      service.stopWantingToPlay()
    }
    on(AVAudioSession.mediaServicesWereResetNotification) { service, _ in
      service.playerNeedsRebuild = true
      service.log("media services reset")
      if service.playlist != nil, !service.awaitingPlan {
        service.block(.playbackFailed)
      }
    }
    on(.AVPlayerItemFailedToPlayToEndTime) { service, note in
      guard !service.isLoading, let playing = service.playing,
        note.object as? AVPlayerItem === playing.item
      else { return }
      service.block(.playbackFailed)
    }
    on(UIApplication.willEnterForegroundNotification) { service, _ in
      service.isInBackground = false
    }
    on(UIApplication.didEnterBackgroundNotification) { service, _ in
      service.isInBackground = true
      guard service.isSessionActive else { return }
      // Cap 40: silent item in background → pause and clear wantsPlay.
      if let playing = service.playing, !playing.hasAudio {
        service.stopWantingToPlay()
      }
      #if DEBUG || WAKETOK_PROBE
        service.backgroundProbeWork?.cancel()
        let work = DispatchWorkItem { [weak service] in
          guard let service, service.isSessionActive,
            UIApplication.shared.applicationState == .background
          else { return }
          service.log(
            "nowPlayingProbe background+2s "
              + "infoEmpty=\(service.nowPlaying.nowPlayingInfoIsEmpty) "
              + "rate=\(service.nowPlaying.publishedRate) "
              + "commands=\(service.nowPlaying.registeredCommandCount) "
              + "otherAudio=\(AVAudioSession.sharedInstance().isOtherAudioPlaying)"
          )
        }
        service.backgroundProbeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
      #endif
    }
  }

  private func on(
    _ name: Notification.Name,
    _ handler: @escaping (ListenModeService, Notification) -> Void
  ) {
    notificationTokens.append(
      NotificationCenter.default.addObserver(
        forName: name,
        object: nil,
        queue: .main
      ) { [weak self] note in
        guard let self else { return }
        handler(self, note)
      }
    )
  }

  // MARK: - Background time

  private func beginBackgroundTime() {
    let previous = backgroundTask
    backgroundTask = UIApplication.shared.beginBackgroundTask(
      withName: "waketok.listen"
    ) { [weak self] in
      self?.log("background time expired")
      self?.endBackgroundTime()
    }
    if previous != .invalid { UIApplication.shared.endBackgroundTask(previous) }
  }

  private func endBackgroundTime() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }

  // MARK: - Log

  private func log(_ event: @autoclosure () -> String) {
    ListenLog.write(logFields(event()))
  }

  private func logFields(_ event: String) -> [String] {
    let app = UIApplication.shared
    let shown = playing?.assetId ?? playlist?.current.assetId
    let left = app.backgroundTimeRemaining
    let states = ["active", "inactive", "background"]
    return [
      "session=\(sessionId)",
      event,
      "title=\(shown.map(nowPlaying.title) ?? "-")",
      "state=\(phase)\(blockReason.map { "(\($0))" } ?? "")",
      "app=\(states[app.applicationState.rawValue])",
      "bgLeft=\(left > 1_000_000 ? "max" : String(format: "%.1f", left))",
    ]
  }
}
