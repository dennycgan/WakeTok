import MediaPlayer
import Photos
import UIKit

/// The part of `MPRemoteCommand` used here, so tests can count handlers.
protocol ListenRemoteCommand: AnyObject {
  var isEnabled: Bool { get set }
  func addTarget(
    handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
  ) -> Any
  func removeTarget(_ target: Any?)
}

extension MPRemoteCommand: ListenRemoteCommand {}

/// Lock Screen info and remote commands of Listen mode. Holds no playback
/// state. Main thread only.
final class ListenNowPlaying {
  enum Action {
    case play, pause, toggle, next, previous
    case seek(Double)
  }

  struct Command {
    let command: ListenRemoteCommand
    let action: (MPRemoteCommandEvent) -> Action?
  }

  var onAction: ((Action) -> MPRemoteCommandHandlerStatus)?

  private let commands: [Command]
  private let fileName: (String) -> String?
  private var targets: [(ListenRemoteCommand, Any)] = []
  private var fallbackTitle = ""
  private var lastTitle: (assetId: String, title: String)?

  private lazy var artwork = Self.appIcon().map { icon in
    MPMediaItemArtwork(boundsSize: icon.size) { _ in icon }
  }

  init(
    commands: [Command] = ListenNowPlaying.systemCommands(),
    fileName: @escaping (String) -> String? = ListenNowPlaying.fileName
  ) {
    self.commands = commands
    self.fileName = fileName
  }

  #if DEBUG || WAKETOK_PROBE
    /// Debug Lock Screen probe only.
    var registeredCommandCount: Int { targets.count }

    var nowPlayingInfoIsEmpty: Bool {
      let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
      return info == nil || info?.isEmpty == true
    }

    var publishedRate: Double {
      MPNowPlayingInfoCenter.default()
        .nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? Double ?? -1
    }
  #endif

  /// Returns whether handlers were added; entering again keeps the old ones.
  @discardableResult
  func start(fallbackTitle: String) -> Bool {
    self.fallbackTitle = fallbackTitle
    lastTitle = nil
    guard targets.isEmpty else { return false }
    for entry in commands {
      entry.command.isEnabled = true
      let target = entry.command.addTarget { [weak self] event in
        let run = { () -> MPRemoteCommandHandlerStatus in
          guard let action = entry.action(event) else { return .commandFailed }
          return self?.onAction?(action) ?? .noActionableNowPlayingItem
        }
        return Thread.isMainThread ? run() : DispatchQueue.main.sync(execute: run)
      }
      targets.append((entry.command, target))
    }
    return true
  }

  /// Handlers must go: with them, normal browsing could take the Lock Screen.
  func stop() {
    for (command, target) in targets { command.removeTarget(target) }
    targets = []
    lastTitle = nil
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
  }

  func update(assetId: String?, elapsed: Double, duration: Double, rate: Double) {
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: assetId.map(title(for:)) ?? fallbackTitle,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: rate,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
    ]
    if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
    if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  func title(for assetId: String) -> String {
    if let lastTitle, lastTitle.assetId == assetId { return lastTitle.title }
    let title = fileName(assetId) ?? fallbackTitle
    lastTitle = (assetId, title)
    return title
  }

  static func systemCommands() -> [Command] {
    let center = MPRemoteCommandCenter.shared()
    return [
      Command(command: center.playCommand) { _ in .play },
      Command(command: center.pauseCommand) { _ in .pause },
      Command(command: center.togglePlayPauseCommand) { _ in .toggle },
      Command(command: center.nextTrackCommand) { _ in .next },
      Command(command: center.previousTrackCommand) { _ in .previous },
      Command(command: center.changePlaybackPositionCommand) { event in
        (event as? MPChangePlaybackPositionCommandEvent).map {
          .seek($0.positionTime)
        }
      },
    ]
  }

  static func fileName(assetId: String) -> String? {
    let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil)
    guard let asset = fetch.firstObject else { return nil }
    return AssetDisplayFileName.displayName(
      mediaType: asset.mediaType,
      resources: PHAssetResource.assetResources(for: asset)
        .map(AssetFileNameResource.init(resource:))
    )
  }

  private static func appIcon() -> UIImage? {
    let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons")
    let primary = (icons as? [String: Any])?["CFBundlePrimaryIcon"]
    let files = (primary as? [String: Any])?["CFBundleIconFiles"] as? [String]
    return files?.last.flatMap { UIImage(named: $0) }
  }
}
