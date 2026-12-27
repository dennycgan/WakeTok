package com.dennycgan.waketok.library

import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId

internal const val PRIMARY_VOLUME_NAME = "external_primary"

internal fun isRemovableVolume(volumeName: String): Boolean = volumeName != PRIMARY_VOLUME_NAME

data class VideoMatchRule(
    val relativePath: String,
    val fileNamePattern: String,
) {
    private val normalizedPath = normalizeMatchPath(relativePath)
    private val regex = Regex(fileNamePattern, RegexOption.IGNORE_CASE)

    fun matches(itemRelativePath: String?, displayName: String?): Boolean {
        if (displayName.isNullOrEmpty()) return false
        val itemPath = normalizeMatchPath(itemRelativePath)
        if (!itemPath.equals(normalizedPath, ignoreCase = true)) {
            return false
        }
        return regex.matches(displayName)
    }

    private companion object {
        fun normalizeMatchPath(raw: String?): String = raw.orEmpty().trim().trim('/')
    }
}

internal data class FolderScanItem(
    val id: MediaId,
    val isVideo: Boolean,
    val timeMs: Long?,
    val bucketId: Long?,
    val bucketDisplayName: String?,
    val relativePath: String?,
    val displayName: String?,
)

data class FolderCover(
    val assetId: MediaId,
    val rank: Long,
)

data class FolderEntry(
    val id: FolderId,
    val displayName: String,
    val relativePath: String,
    val onRemovableVolume: Boolean,
    val itemCount: Long,
    val cover: FolderCover,
)

data class FolderCatalog(
    val libraryState: String,
    val photoCount: Long,
    val videoCount: Long,
    val volumeNames: List<String>,
    val folders: List<FolderEntry>,
    val newestVideo: FolderCover?,
    val matchedVideoCount: Long,
    val newestMatchedVideo: FolderCover?,
)

internal fun normalizeFolderLabels(
    rawDisplayName: String?,
    rawRelativePath: String?,
): Pair<String, String> {
    val trimmedPath = rawRelativePath.orEmpty().trim()
    if (trimmedPath == "/") {
        return "" to ""
    }
    val displayName = rawDisplayName.orEmpty().trim()
    if (trimmedPath.isEmpty()) {
        return if (displayName.isEmpty()) "" to "" else displayName to "$displayName/"
    }
    val cleaned = trimmedPath.trim('/')
    val normalizedPath = if (cleaned.isEmpty()) "" else "$cleaned/"
    return displayName to normalizedPath
}

internal fun sumLibraryCounts(perVolume: Collection<LibraryCounts>): LibraryCounts {
    var photos = 0L
    var videos = 0L
    for (counts in perVolume) {
        photos += counts.photos
        videos += counts.videos
    }
    return LibraryCounts(photos = photos, videos = videos)
}

internal fun buildLimitedFolderCatalog(
    libraryState: String,
    volumeNames: List<String>,
    perVolumeCounts: Collection<LibraryCounts>,
): FolderCatalog {
    val totals = sumLibraryCounts(perVolumeCounts)
    return FolderCatalog(
        libraryState = libraryState,
        photoCount = totals.photos,
        videoCount = totals.videos,
        volumeNames = volumeNames.sorted(),
        folders = emptyList(),
        newestVideo = null,
        matchedVideoCount = 0L,
        newestMatchedVideo = null,
    )
}

internal fun buildFolderCatalog(
    libraryState: String,
    volumeNames: List<String>,
    items: List<FolderScanItem>,
    videoMatch: VideoMatchRule?,
): FolderCatalog {
    var photoCount = 0L
    var videoCount = 0L

    val sorted = items.sortedWith(
        Comparator { left, right ->
            compareLibraryOrder(left.timeMs, left.id, right.timeMs, right.id)
        },
    )

    class BucketAccumulator(
        val id: FolderId,
        val displayName: String,
        val relativePath: String,
        val cover: FolderCover,
    ) {
        var count: Long = 0L
    }

    val buckets = LinkedHashMap<FolderId, BucketAccumulator>()
    var newestVideo: FolderCover? = null
    var matchedVideoCount = 0L
    var newestMatchedVideo: FolderCover? = null

    sorted.forEachIndexed { index, item ->
        val rank = index.toLong()
        if (item.isVideo) {
            videoCount++
            if (newestVideo == null) {
                newestVideo = FolderCover(assetId = item.id, rank = rank)
            }
            if (videoMatch != null && videoMatch.matches(item.relativePath, item.displayName)) {
                matchedVideoCount++
                if (newestMatchedVideo == null) {
                    newestMatchedVideo = FolderCover(assetId = item.id, rank = rank)
                }
            }
        } else {
            photoCount++
        }

        val bucketId = item.bucketId ?: return@forEachIndexed
        val folderId = FolderId(item.id.volumeName, bucketId)
        val existing = buckets[folderId]
        if (existing != null) {
            existing.count++
        } else {
            val (displayName, relativePath) = normalizeFolderLabels(
                rawDisplayName = item.bucketDisplayName,
                rawRelativePath = item.relativePath,
            )
            val created = BucketAccumulator(
                id = folderId,
                displayName = displayName,
                relativePath = relativePath,
                cover = FolderCover(assetId = item.id, rank = rank),
            )
            created.count = 1L
            buckets[folderId] = created
        }
    }

    val folders = buckets.values.map { bucket ->
        FolderEntry(
            id = bucket.id,
            displayName = bucket.displayName,
            relativePath = bucket.relativePath,
            onRemovableVolume = isRemovableVolume(bucket.id.volumeName),
            itemCount = bucket.count,
            cover = bucket.cover,
        )
    }

    return FolderCatalog(
        libraryState = libraryState,
        photoCount = photoCount,
        videoCount = videoCount,
        volumeNames = volumeNames.sorted(),
        folders = folders,
        newestVideo = newestVideo,
        matchedVideoCount = matchedVideoCount,
        newestMatchedVideo = newestMatchedVideo,
    )
}

internal fun mergeAndSortResolvedAssets(assets: List<LibraryAsset>): List<String> {
    if (assets.isEmpty()) return emptyList()
    val deduplicated = LinkedHashMap<MediaId, LibraryAsset>(assets.size)
    for (asset in assets) {
        deduplicated.putIfAbsent(asset.id, asset)
    }
    return sortLibraryAssets(deduplicated.values.toList()).map { it.id.encode() }
}

internal fun resolveFoldersFromSources(
    folderIdentifiers: List<String>,
    videoMatch: VideoMatchRule?,
    mountedVolumes: Set<String>,
    scanner: VolumeScanner,
    queryBucketPhotos: (volume: String, buckets: Set<Long>) -> List<LibraryAsset>,
    queryBucketVideos: (volume: String, buckets: Set<Long>) -> List<LibraryAsset>,
    queryAllVideos: (volume: String) -> List<FolderScanItem>,
): List<String> {
    val bucketsByVolume = LinkedHashMap<String, MutableSet<Long>>()
    for (raw in folderIdentifiers) {
        val parsed = FolderId.parse(raw) ?: continue
        bucketsByVolume.getOrPut(parsed.volumeName) { LinkedHashSet() }.add(parsed.bucketId)
    }
    val volumesToScan =
        if (videoMatch != null) {
            mountedVolumes.sorted()
        } else {
            bucketsByVolume.keys.filter { it in mountedVolumes }.sorted()
        }
    if (volumesToScan.isEmpty()) {
        return emptyList()
    }

    val scan =
        scanner.scanVolumes(volumesToScan) { volume ->
            val buckets = bucketsByVolume[volume].orEmpty()
            val assets = ArrayList<LibraryAsset>()
            if (buckets.isNotEmpty()) {
                assets += queryBucketPhotos(volume, buckets)
            }
            if (videoMatch != null) {
                for (video in queryAllVideos(volume)) {
                    val inBucket = video.bucketId != null && video.bucketId in buckets
                    if (inBucket || videoMatch.matches(video.relativePath, video.displayName)) {
                        assets += LibraryAsset(id = video.id, isVideo = true, timeMs = video.timeMs)
                    }
                }
            } else if (buckets.isNotEmpty()) {
                assets += queryBucketVideos(volume, buckets)
            }
            assets
        }

    val collected = ArrayList<LibraryAsset>()
    for (assets in scan.perVolume.values) {
        collected += assets
    }
    return mergeAndSortResolvedAssets(collected)
}
