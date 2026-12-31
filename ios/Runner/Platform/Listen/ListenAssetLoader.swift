import AVFoundation
import Foundation
import Photos

enum ListenAssetResult {
  /// [hasAudio] is false for videos with no audio track. Cap 40 plays them.
  case ready(AVAsset, hasAudio: Bool)
  case blocked(ListenBlockReasonDto)

  var summary: String {
    switch self {
    case .ready(_, let hasAudio): return "ready(hasAudio=\(hasAudio))"
    case .blocked(let reason): return "blocked(\(reason))"
    }
  }
}

protocol ListenAssetLoading: AnyObject {
  /// Calls [completion] once, later, on the main thread.
  func load(
    assetId: String,
    completion: @escaping (ListenAssetResult) -> Void
  )
}

/// Loads on-device videos. Never uses the network. Silent videos are ready.
final class ListenAssetLoader: ListenAssetLoading {
  private let queue = DispatchQueue(
    label: "com.dennycgan.waketok.listen.asset",
    qos: .userInitiated
  )

  func load(
    assetId: String,
    completion: @escaping (ListenAssetResult) -> Void
  ) {
    let finish: (ListenAssetResult) -> Void = { result in
      DispatchQueue.main.async { completion(result) }
    }
    queue.async {
      let fetch = PHAsset.fetchAssets(withLocalIdentifiers: [assetId], options: nil)
      // Recently Deleted videos can still be fetched by id.
      guard let asset = fetch.firstObject, asset.mediaType == .video,
        !PhotoLibraryService.isInRecentlyDeletedSmartAlbum(asset)
      else {
        finish(.blocked(.assetMissing))
        return
      }
      let options = PHVideoRequestOptions()
      options.isNetworkAccessAllowed = false
      options.deliveryMode = .highQualityFormat
      PHImageManager.default().requestAVAsset(forVideo: asset, options: options) {
        avAsset, _, info in
        guard let avAsset else {
          finish(.blocked(Self.isInCloud(info) ? .notOnDevice : .playbackFailed))
          return
        }
        avAsset.loadTracks(withMediaType: .audio) { tracks, _ in
          guard let tracks else {
            finish(.blocked(.playbackFailed))
            return
          }
          finish(.ready(avAsset, hasAudio: !tracks.isEmpty))
        }
      }
    }
  }

  private static func isInCloud(_ info: [AnyHashable: Any]?) -> Bool {
    if info?[PHImageResultIsInCloudKey] as? Bool == true { return true }
    let error = info?[PHImageErrorKey] as? NSError
    return error?.domain == PHPhotosErrorDomain
      && error?.code == PHPhotosError.networkAccessRequired.rawValue
  }
}
