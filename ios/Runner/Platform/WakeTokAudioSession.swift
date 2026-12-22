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
/// One instance is created by `AppDelegate` and passed to
/// `PlaybackApiHost` and `LivePhotoApiHost`.
final class WakeTokAudioSession {
  /// Latest user Mute value received from either channel.
  private(set) var userMuted = false

  var videoIsPlaying: (() -> Bool)?
  var applyVideoMute: ((Bool) -> Void)?
  var applyLiveMute: ((Bool) -> Void)?

  private let categoryAccess: WakeTokAudioSessionCategoryAccess

  init(categoryAccess: WakeTokAudioSessionCategoryAccess = SystemAudioSessionCategoryAccess()) {
    self.categoryAccess = categoryAccess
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
