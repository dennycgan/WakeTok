import Foundation
import Photos
import UniformTypeIdentifiers

/// One PhotoKit resource reduced to the fields the display-name rule reads.
struct AssetFileNameResource {
  let type: PHAssetResourceType
  let originalFilename: String?

  init(type: PHAssetResourceType, originalFilename: String?) {
    self.type = type
    self.originalFilename = originalFilename
  }

  init(resource: PHAssetResource) {
    // originalFilename is imported as non-optional, but it can be nil at
    // runtime; read it as String? so a missing name stays nil. Do not remove.
    let name: String? = resource.originalFilename
    self.init(type: resource.type, originalFilename: name)
  }
}

/// Cap 37: display file name shared by the "…" half-sheet and, later, the
/// lock-screen playback box. Pure: callers supply the resource list.
enum AssetDisplayFileName {
  /// Photos and Live Photos use the `.photo` resource; videos use `.video`.
  /// Edited renditions (`.fullSizePhoto`, `.fullSizeVideo`) are never used.
  /// Returns nil when the resource is missing or its name is empty.
  static func displayName(
    mediaType: PHAssetMediaType,
    resources: [AssetFileNameResource]
  ) -> String? {
    let wanted: PHAssetResourceType
    switch mediaType {
    case .image:
      wanted = .photo
    case .video:
      wanted = .video
    default:
      return nil
    }
    guard
      let resource = resources.first(where: { $0.type == wanted }),
      let name = resource.originalFilename,
      !name.isEmpty
    else {
      return nil
    }
    let result = removingDeclaredExtension(from: name)
    return result.isEmpty ? nil : result
  }

  /// Removes only the last extension, and only when the system declares a
  /// type for it. "Talk Vol.1.mov" → "Talk Vol.1"; "Talk Vol.1" is unchanged.
  static func removingDeclaredExtension(from name: String) -> String {
    let nsName = name as NSString
    let ext = nsName.pathExtension
    guard !ext.isEmpty,
      let type = UTType(filenameExtension: ext),
      type.isDeclared
    else {
      return name
    }
    return nsName.deletingPathExtension
  }
}
