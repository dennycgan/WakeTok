import AVFoundation
import Foundation

/// Cap 36: category read and write used by [WakeTokAudioSession].
///
/// Tests replace this with a fake so switching order, skipped repeats and
/// failed writes can be asserted without changing the system audio session.
protocol WakeTokAudioSessionCategoryAccess: AnyObject {
  var category: AVAudioSession.Category { get }
  func setCategory(_ category: AVAudioSession.Category) throws
}

/// Production access to the shared `AVAudioSession`.
final class SystemAudioSessionCategoryAccess: WakeTokAudioSessionCategoryAccess {
  var category: AVAudioSession.Category {
    AVAudioSession.sharedInstance().category
  }

  func setCategory(_ category: AVAudioSession.Category) throws {
    try AVAudioSession.sharedInstance().setCategory(category)
  }
}

/// Cap 39: the session calls only Listen mode needs. Separate from
/// [WakeTokAudioSessionCategoryAccess] because normal browsing never
/// activates the session (ADR-078 D6).
protocol ListenAudioSessionAccess: AnyObject {
  func setPlaybackCategory() throws
  func activate() throws
  func deactivate() throws
}

final class SystemListenAudioSessionAccess: ListenAudioSessionAccess {
  func setPlaybackCategory() throws {
    try AVAudioSession.sharedInstance()
      .setCategory(.playback, mode: .default, options: [])
  }

  func activate() throws {
    try AVAudioSession.sharedInstance().setActive(true)
  }

  func deactivate() throws {
    try AVAudioSession.sharedInstance()
      .setActive(false, options: .notifyOthersOnDeactivation)
  }
}

/// Cap 36: the single Host-side owner of the app audio session.
///
/// Serves video and Live Photo playback. Future Background Audio should
/// connect through this object.
///
/// Mute on: mute video and Live players, then switch to `ambient`.
/// Mute off while the current video is playing: switch to `soloAmbient`,
/// then unmute the players. Mute off otherwise: update player mute only.
/// The Live channel never switches the session to `soloAmbient`.
/// Main thread only.
///
/// Cap 39: while Listen mode is on, the category stays `playback`. Mute
/// changes are stored and applied to the players only.
///
/// One instance is created by `AppDelegate` and passed to
/// `PlaybackApiHost` and `LivePhotoApiHost`.
final class WakeTokAudioSession {
  /// Latest user Mute value received from either channel.
  private(set) var userMuted = false

  var videoIsPlaying: (() -> Bool)?
  var applyVideoMute: ((Bool) -> Void)?
  var applyLiveMute: ((Bool) -> Void)?

  /// Cap 39: the video and Live Photo hosts read this when a command runs.
  private(set) var isListening = false
  var suspendVideoForListen: (() -> Void)?
  var suspendLiveForListen: (() -> Void)?

  private let categoryAccess: WakeTokAudioSessionCategoryAccess
  private let listenAccess: ListenAudioSessionAccess

  init(
    categoryAccess: WakeTokAudioSessionCategoryAccess = SystemAudioSessionCategoryAccess(),
    listenAccess: ListenAudioSessionAccess = SystemListenAudioSessionAccess()
  ) {
    self.categoryAccess = categoryAccess
    self.listenAccess = listenAccess
  }

  /// On failure the previous category is back and Listen mode is off.
  func beginListen() throws {
    let previousCategory = categoryAccess.category
    isListening = true
    suspendVideoForListen?()
    suspendLiveForListen?()
    do {
      try activateForListen()
    } catch {
      writeCategoryIfNeeded(previousCategory)
      isListening = false
      throw error
    }
  }

  /// Sets the category every time: a media services reset clears it.
  func activateForListen() throws {
    try listenAccess.setPlaybackCategory()
    try listenAccess.activate()
  }

  /// The Listen player must be stopped first.
  func endListen() {
    guard isListening else { return }
    do {
      try listenAccess.deactivate()
    } catch {
      NSLog(
        "WakeTok audio session: deactivation failed: %@",
        String(describing: error)
      )
    }
    writeCategoryIfNeeded(userMuted ? .ambient : .soloAmbient)
    isListening = false
  }

  func handleVideoMuteChange(muted: Bool, applyVideoMute localApply: () -> Void) {
    if muted {
      userMuted = true
      localApply()
      applyLiveMute?(true)
      setCategoryIfNeeded(.ambient)
      return
    }

    userMuted = false
    if videoIsPlaying?() == true {
      setCategoryIfNeeded(.soloAmbient)
    }
    localApply()
    applyLiveMute?(false)
  }

  func handleLiveMuteChange(muted: Bool, applyLiveMute localApply: () -> Void) {
    if muted {
      userMuted = true
      localApply()
      applyVideoMute?(true)
      setCategoryIfNeeded(.ambient)
      return
    }

    userMuted = false
    localApply()
    applyVideoMute?(false)
  }

  /// Called immediately before each video `play()`.
  func prepareForVideoPlay() {
    setCategoryIfNeeded(userMuted ? .ambient : .soloAmbient)
  }

  private func setCategoryIfNeeded(_ category: AVAudioSession.Category) {
    guard !isListening else { return }
    writeCategoryIfNeeded(category)
  }

  private func writeCategoryIfNeeded(_ category: AVAudioSession.Category) {
    guard categoryAccess.category != category else { return }
    do {
      try categoryAccess.setCategory(category)
    } catch {
      NSLog(
        "WakeTok audio session: setCategory(%@) failed: %@",
        category.rawValue,
        String(describing: error)
      )
    }
  }
}
