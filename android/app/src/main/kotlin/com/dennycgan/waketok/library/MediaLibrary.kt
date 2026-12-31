package com.dennycgan.waketok.library

import android.annotation.SuppressLint
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.SystemClock
import android.provider.MediaStore
import com.dennycgan.waketok.MediaId
import java.util.concurrent.atomic.AtomicReference

class MediaLibrary(
    context: Context,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) {
    private val appContext = context.applicationContext
    private val resolver: ContentResolver = appContext.contentResolver
    private val lastLibraryState = AtomicReference<String?>(null)
    private val scanner =
        VolumeScanner(
            readVolumes = ::volumeNames,
            onVolumeLost = LibraryLog::removableVolumeLost,
        )

    fun totals(): LibraryCounts {
        val scan =
            scanner.scanVolumes(volumeNames().sorted()) { volume ->
                val photos = countVolume(volume, isVideo = false)
                val videos = countVolume(volume, isVideo = true)
                LibraryCounts(photos = photos, videos = videos)
            }
        return sumLibraryCounts(scan.perVolume.values)
    }

    fun listAll(): List<LibraryAsset> = sortLibraryAssets(queryAssets(true, true))

    fun listPhotos(): List<LibraryAsset> = sortLibraryAssets(queryAssets(true, false))

    fun listVideos(): List<LibraryAsset> = sortLibraryAssets(queryAssets(false, true))

    fun videoUri(id: MediaId): Uri =
        ContentUris.withAppendedId(collectionUri(id.volumeName, isVideo = true), id.id)

    fun exists(id: MediaId): Boolean {
        return scanner.lookupOnVolume(id.volumeName) {
            existsIn(id, isVideo = false) || existsIn(id, isVideo = true)
        } ?: false
    }

    fun libraryState(): String = computeLibraryState(logResult = true)

    fun listFolders(
        videoMatch: VideoMatchRule?,
        limited: Boolean,
    ): FolderCatalog {
        val startMs = elapsedMs()
        // Read library state BEFORE scanning contents so mutations that race
        // with the scan invalidate the snapshot on the next round.
        val state = computeLibraryState(logResult = false)
        val mounted = volumeNames().sorted()
        val catalog =
            if (limited) {
                val scan =
                    scanner.scanVolumes(mounted) { volume ->
                        val photos = countVolume(volume, isVideo = false)
                        val videos = countVolume(volume, isVideo = true)
                        LibraryCounts(photos = photos, videos = videos)
                    }
                buildLimitedFolderCatalog(
                    libraryState = state,
                    volumeNames = scan.survivingVolumes,
                    perVolumeCounts = scan.perVolume.values,
                )
            } else {
                val scan =
                    scanner.scanVolumes(mounted) { volume ->
                        val rows = ArrayList<FolderScanItem>()
                        rows += queryFolderScanVolume(volume, isVideo = false)
                        rows += queryFolderScanVolume(volume, isVideo = true)
                        rows
                    }
                val allItems = ArrayList<FolderScanItem>()
                for (rows in scan.perVolume.values) {
                    allItems += rows
                }
                buildFolderCatalog(
                    libraryState = state,
                    volumeNames = scan.survivingVolumes,
                    items = allItems,
                    videoMatch = videoMatch,
                )
            }
        LibraryLog.listFolders(
            volumeCount = catalog.volumeNames.size,
            folderCount = catalog.folders.size,
            itemCount = catalog.photoCount + catalog.videoCount,
            elapsedMs = elapsedMs() - startMs,
        )
        return catalog
    }

    fun resolveFolders(
        folderIdentifiers: List<String>,
        videoMatch: VideoMatchRule?,
    ): List<String> {
        val startMs = elapsedMs()
        val resolved =
            resolveFoldersFromSources(
                folderIdentifiers = folderIdentifiers,
                videoMatch = videoMatch,
                mountedVolumes = volumeNames(),
                scanner = scanner,
                queryBucketPhotos = { volume, buckets ->
                    queryBucketsOnVolume(volume, isVideo = false, buckets = buckets)
                },
                queryBucketVideos = { volume, buckets ->
                    queryBucketsOnVolume(volume, isVideo = true, buckets = buckets)
                },
                queryAllVideos = { volume -> queryVideosForResolveOnVolume(volume) },
            )
        LibraryLog.resolveFolders(
            folderCount = folderIdentifiers.size,
            hasVideoMatch = videoMatch != null,
            itemCount = resolved.size,
            elapsedMs = elapsedMs() - startMs,
        )
        return resolved
    }

    /** Every visible item, newest first, with the relative path exactly as stored. */
    internal fun folderItems(): List<FolderScanItem> {
        val scan =
            scanner.scanVolumes(volumeNames().sorted()) { volume ->
                queryFolderScanVolume(volume, isVideo = false) + queryFolderScanVolume(volume, isVideo = true)
            }
        return scan.perVolume.values.flatten().sortedWith { left, right ->
            compareLibraryOrder(left.timeMs, left.id, right.timeMs, right.id)
        }
    }

    internal fun folderItem(id: MediaId): FolderScanItem? {
        return scanner.lookupOnVolume(id.volumeName) {
            for (isVideo in listOf(false, true)) {
                val item =
                    rawQuery(
                        collectionUri(id.volumeName, isVideo),
                        VIDEO_RESOLVE_PROJECTION,
                        "${MediaStore.MediaColumns._ID}=? AND (${LibraryQuery.selection(sdkInt)})",
                        arrayOf(id.id.toString()),
                    ).use { cursor ->
                        if (!cursor.moveToFirst()) return@use null
                        FolderScanItem(
                            id = id,
                            isVideo = isVideo,
                            timeMs = null,
                            bucketId = longOrNull(cursor, cursor.getColumnIndex(MediaStore.MediaColumns.BUCKET_ID)),
                            bucketDisplayName = null,
                            relativePath = stringOrNull(
                                cursor,
                                cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH),
                            ),
                            displayName = null,
                        )
                    }
                if (item != null) return@lookupOnVolume item
            }
            null
        }
    }

    internal fun mediaUri(id: MediaId, signal: CancellationSignal?): Uri? {
        return scanner.lookupOnVolume(id.volumeName) {
            val type = MediaStore.Files.FileColumns.MEDIA_TYPE
            rawQuery(
                MediaStore.Files.getContentUri(id.volumeName),
                MEDIA_TYPE_PROJECTION,
                "${MediaStore.MediaColumns._ID}=? AND $type IN (?,?) AND (${LibraryQuery.selection(sdkInt)})",
                arrayOf(
                    id.id.toString(),
                    MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString(),
                ),
                signal,
            ).use { cursor ->
                if (!cursor.moveToFirst()) return@lookupOnVolume null
                val isVideo = cursor.getInt(cursor.getColumnIndexOrThrow(type)) ==
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO
                ContentUris.withAppendedId(collectionUri(id.volumeName, isVideo), id.id)
            }
        }
    }

    internal fun details(id: MediaId, signal: CancellationSignal): MediaDetails? {
        return scanner.lookupOnVolume(id.volumeName) {
            val type = MediaStore.Files.FileColumns.MEDIA_TYPE
            rawQuery(
                MediaStore.Files.getContentUri(id.volumeName),
                DETAIL_PROJECTION,
                "${MediaStore.MediaColumns._ID}=? AND $type IN (?,?) AND (${LibraryQuery.selection(sdkInt)})",
                arrayOf(
                    id.id.toString(),
                    MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE.toString(),
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toString(),
                ),
                signal,
            ).use { cursor ->
                if (!cursor.moveToFirst()) return@lookupOnVolume null
                fun number(column: String) = longOrNull(cursor, cursor.getColumnIndex(column))
                val isVideo = cursor.getInt(cursor.getColumnIndexOrThrow(type)) ==
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO
                MediaDetails(
                    uri = ContentUris.withAppendedId(collectionUri(id.volumeName, isVideo), id.id),
                    isVideo = isVideo,
                    timeMs = mediaTimeMs(
                        number(MediaStore.MediaColumns.DATE_TAKEN),
                        number(MediaStore.MediaColumns.DATE_MODIFIED),
                        number(MediaStore.MediaColumns.DATE_ADDED),
                    ),
                    sizeBytes = number(MediaStore.MediaColumns.SIZE)?.takeIf { it > 0 },
                    durationMs = number(MediaStore.MediaColumns.DURATION)?.takeIf { it >= 0 },
                    width = number(MediaStore.MediaColumns.WIDTH)?.toInt(),
                    height = number(MediaStore.MediaColumns.HEIGHT)?.toInt(),
                    orientation = number(MediaStore.MediaColumns.ORIENTATION)?.toInt(),
                    mimeType = cursor.getString(cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.MIME_TYPE)),
                    displayName = cursor.getString(
                        cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.DISPLAY_NAME),
                    ),
                    relativePath = stringOrNull(
                        cursor,
                        cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH),
                    ),
                )
            }
        }
    }

    private fun computeLibraryState(logResult: Boolean): String {
        val startMs = elapsedMs()
        val mounted = volumeNames().sorted()
        val state =
            if (sdkInt >= Build.VERSION_CODES.R) {
                val scan =
                    scanner.scanVolumes(mounted) { volume ->
                        VolumeVersionGeneration(
                            volumeName = volume,
                            version = MediaStore.getVersion(appContext, volume),
                            generation = volumeGeneration(volume),
                        )
                    }
                buildApi30LibraryState(
                    entries = scan.perVolume.values.toList(),
                    lostVolumeCount = scanner.lostCount(),
                )
            } else {
                val scan =
                    scanner.scanVolumes(mounted) { volume ->
                        val version = MediaStore.getVersion(appContext, volume)
                        val accumulator = VolumeChecksumAccumulator()
                        accumulateChecksumVolume(volume, isVideo = false, accumulator)
                        accumulateChecksumVolume(volume, isVideo = true, accumulator)
                        VolumeChecksumEntry(
                            volumeName = volume,
                            version = version,
                            checksum = accumulator.checksum(),
                            itemCount = accumulator.count(),
                        )
                    }
                buildApi29LibraryState(
                    entries = scan.perVolume.values.toList(),
                    lostVolumeCount = scanner.lostCount(),
                )
            }
        val previous = lastLibraryState.getAndSet(state)
        if (logResult) {
            LibraryLog.libraryState(
                changed = previous != null && previous != state,
                elapsedMs = elapsedMs() - startMs,
            )
        }
        return state
    }

    @SuppressLint("NewApi")
    private fun volumeGeneration(volume: String): Long =
        MediaStore.getGeneration(appContext, volume)

    private fun accumulateChecksumVolume(
        volume: String,
        isVideo: Boolean,
        accumulator: VolumeChecksumAccumulator,
    ) {
        rawQuery(
            collectionUri(volume, isVideo),
            CHECKSUM_PROJECTION,
            LibraryQuery.selection(sdkInt),
            null,
        ).use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            val takenIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_TAKEN)
            val modifiedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
            val addedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED)
            val bucketIndex = cursor.getColumnIndex(MediaStore.MediaColumns.BUCKET_ID)
            val nameIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
            while (cursor.moveToNext()) {
                accumulator.add(
                    volumeName = volume,
                    id = cursor.getLong(idIndex),
                    isVideo = isVideo,
                    bucketId = longOrNull(cursor, bucketIndex),
                    displayName = stringOrNull(cursor, nameIndex),
                    timeMs =
                        mediaTimeMs(
                            dateTakenMs = longOrNull(cursor, takenIndex),
                            dateModifiedSeconds = longOrNull(cursor, modifiedIndex),
                            dateAddedSeconds = longOrNull(cursor, addedIndex),
                        ),
                )
            }
        }
    }

    private fun queryAssets(
        includePhotos: Boolean,
        includeVideos: Boolean,
    ): List<LibraryAsset> {
        val scan =
            scanner.scanVolumes(volumeNames().sorted()) { volume ->
                val rows = ArrayList<LibraryAsset>()
                if (includePhotos) {
                    rows += queryVolume(volume, isVideo = false)
                }
                if (includeVideos) {
                    rows += queryVolume(volume, isVideo = true)
                }
                rows
            }
        val assets = ArrayList<LibraryAsset>()
        for (rows in scan.perVolume.values) {
            assets += rows
        }
        return assets
    }

    private fun countVolume(volume: String, isVideo: Boolean): Long {
        rawQuery(
            collectionUri(volume, isVideo),
            COUNT_PROJECTION,
            LibraryQuery.selection(sdkInt),
            null,
        ).use { cursor ->
            return cursor.count.toLong()
        }
    }

    private fun queryVolume(volume: String, isVideo: Boolean): List<LibraryAsset> {
        val assets = ArrayList<LibraryAsset>()
        rawQuery(
            collectionUri(volume, isVideo),
            ASSET_PROJECTION,
            LibraryQuery.selection(sdkInt),
            null,
        ).use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            val takenIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_TAKEN)
            val modifiedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
            val addedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED)
            while (cursor.moveToNext()) {
                assets +=
                    LibraryAsset(
                        id = MediaId(volume, cursor.getLong(idIndex)),
                        isVideo = isVideo,
                        timeMs =
                            mediaTimeMs(
                                dateTakenMs = longOrNull(cursor, takenIndex),
                                dateModifiedSeconds = longOrNull(cursor, modifiedIndex),
                                dateAddedSeconds = longOrNull(cursor, addedIndex),
                            ),
                    )
            }
        }
        return assets
    }

    private fun queryFolderScanVolume(volume: String, isVideo: Boolean): List<FolderScanItem> {
        val items = ArrayList<FolderScanItem>()
        rawQuery(
            collectionUri(volume, isVideo),
            FOLDER_SCAN_PROJECTION,
            LibraryQuery.selection(sdkInt),
            null,
        ).use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            val takenIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_TAKEN)
            val modifiedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
            val addedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED)
            val bucketIdIndex = cursor.getColumnIndex(MediaStore.MediaColumns.BUCKET_ID)
            val bucketNameIndex = cursor.getColumnIndex(MediaStore.MediaColumns.BUCKET_DISPLAY_NAME)
            val relativePathIndex = cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH)
            val displayNameIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
            while (cursor.moveToNext()) {
                items +=
                    FolderScanItem(
                        id = MediaId(volume, cursor.getLong(idIndex)),
                        isVideo = isVideo,
                        timeMs =
                            mediaTimeMs(
                                dateTakenMs = longOrNull(cursor, takenIndex),
                                dateModifiedSeconds = longOrNull(cursor, modifiedIndex),
                                dateAddedSeconds = longOrNull(cursor, addedIndex),
                            ),
                        bucketId = longOrNull(cursor, bucketIdIndex),
                        bucketDisplayName = stringOrNull(cursor, bucketNameIndex),
                        relativePath = stringOrNull(cursor, relativePathIndex),
                        displayName = stringOrNull(cursor, displayNameIndex),
                    )
            }
        }
        return items
    }

    private fun queryBucketsOnVolume(
        volume: String,
        isVideo: Boolean,
        buckets: Set<Long>,
    ): List<LibraryAsset> {
        val assets = ArrayList<LibraryAsset>()
        val baseSelection = LibraryQuery.selection(sdkInt)
        for (chunk in buckets.chunked(BUCKET_IN_CHUNK_SIZE)) {
            val placeholders = chunk.joinToString(separator = ",") { "?" }
            val selection = "($baseSelection) AND ${MediaStore.MediaColumns.BUCKET_ID} IN ($placeholders)"
            val args = chunk.map { it.toString() }.toTypedArray()
            rawQuery(
                collectionUri(volume, isVideo),
                ASSET_PROJECTION,
                selection,
                args,
            ).use { cursor ->
                val idIndex = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
                val takenIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_TAKEN)
                val modifiedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
                val addedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED)
                while (cursor.moveToNext()) {
                    assets +=
                        LibraryAsset(
                            id = MediaId(volume, cursor.getLong(idIndex)),
                            isVideo = isVideo,
                            timeMs =
                                mediaTimeMs(
                                    dateTakenMs = longOrNull(cursor, takenIndex),
                                    dateModifiedSeconds = longOrNull(cursor, modifiedIndex),
                                    dateAddedSeconds = longOrNull(cursor, addedIndex),
                                ),
                        )
                }
            }
        }
        return assets
    }

    private fun queryVideosForResolveOnVolume(volume: String): List<FolderScanItem> {
        val items = ArrayList<FolderScanItem>()
        rawQuery(
            collectionUri(volume, isVideo = true),
            VIDEO_RESOLVE_PROJECTION,
            LibraryQuery.selection(sdkInt),
            null,
        ).use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            val takenIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_TAKEN)
            val modifiedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_MODIFIED)
            val addedIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DATE_ADDED)
            val bucketIdIndex = cursor.getColumnIndex(MediaStore.MediaColumns.BUCKET_ID)
            val relativePathIndex = cursor.getColumnIndex(MediaStore.MediaColumns.RELATIVE_PATH)
            val displayNameIndex = cursor.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME)
            while (cursor.moveToNext()) {
                items +=
                    FolderScanItem(
                        id = MediaId(volume, cursor.getLong(idIndex)),
                        isVideo = true,
                        timeMs =
                            mediaTimeMs(
                                dateTakenMs = longOrNull(cursor, takenIndex),
                                dateModifiedSeconds = longOrNull(cursor, modifiedIndex),
                                dateAddedSeconds = longOrNull(cursor, addedIndex),
                            ),
                        bucketId = longOrNull(cursor, bucketIdIndex),
                        bucketDisplayName = null,
                        relativePath = stringOrNull(cursor, relativePathIndex),
                        displayName = stringOrNull(cursor, displayNameIndex),
                    )
            }
        }
        return items
    }

    private fun existsIn(id: MediaId, isVideo: Boolean): Boolean {
        rawQuery(
            collectionUri(id.volumeName, isVideo),
            arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns._ID}=? AND (${LibraryQuery.selection(sdkInt)})",
            arrayOf(id.id.toString()),
        ).use { cursor ->
            return cursor.moveToFirst()
        }
    }

    private fun rawQuery(
        uri: Uri,
        projection: Array<String>,
        selection: String,
        selectionArgs: Array<String>?,
        signal: CancellationSignal? = null,
    ): Cursor {
        val cursor =
            try {
                resolver.query(uri, projection, selection, selectionArgs, null, signal)
            } catch (_: SecurityException) {
                throw LibraryUnauthorizedException()
            }
        if (cursor == null) {
            throw NullCursorException()
        }
        return cursor
    }

    private fun volumeNames(): Set<String> {
        return try {
            MediaStore.getExternalVolumeNames(appContext)
        } catch (_: SecurityException) {
            throw LibraryUnauthorizedException()
        }
    }

    private fun collectionUri(volume: String, isVideo: Boolean): Uri {
        return if (isVideo) {
            MediaStore.Video.Media.getContentUri(volume)
        } else {
            MediaStore.Images.Media.getContentUri(volume)
        }
    }

    private fun longOrNull(cursor: Cursor, index: Int): Long? {
        if (index < 0 || cursor.isNull(index)) {
            return null
        }
        return cursor.getLong(index)
    }

    private fun stringOrNull(cursor: Cursor, index: Int): String? {
        if (index < 0 || cursor.isNull(index)) {
            return null
        }
        return cursor.getString(index)
    }

    private fun elapsedMs(): Long = SystemClock.elapsedRealtime()

    companion object {
        private const val BUCKET_IN_CHUNK_SIZE = 200
        private val COUNT_PROJECTION = arrayOf(MediaStore.MediaColumns._ID)
        private val MEDIA_TYPE_PROJECTION = arrayOf(MediaStore.Files.FileColumns.MEDIA_TYPE)
        private val ASSET_PROJECTION =
            arrayOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DATE_TAKEN,
                MediaStore.MediaColumns.DATE_MODIFIED,
                MediaStore.MediaColumns.DATE_ADDED,
            )
        private val FOLDER_SCAN_PROJECTION =
            ASSET_PROJECTION + arrayOf(
                MediaStore.MediaColumns.BUCKET_ID,
                MediaStore.MediaColumns.BUCKET_DISPLAY_NAME,
                MediaStore.MediaColumns.RELATIVE_PATH,
                MediaStore.MediaColumns.DISPLAY_NAME,
            )
        private val VIDEO_RESOLVE_PROJECTION =
            ASSET_PROJECTION + arrayOf(
                MediaStore.MediaColumns.BUCKET_ID,
                MediaStore.MediaColumns.RELATIVE_PATH,
                MediaStore.MediaColumns.DISPLAY_NAME,
            )
        private val CHECKSUM_PROJECTION =
            ASSET_PROJECTION + arrayOf(
                MediaStore.MediaColumns.BUCKET_ID,
                MediaStore.MediaColumns.DISPLAY_NAME,
            )
        private val DETAIL_PROJECTION =
            ASSET_PROJECTION + arrayOf(
                MediaStore.Files.FileColumns.MEDIA_TYPE,
                MediaStore.MediaColumns.SIZE,
                MediaStore.MediaColumns.DURATION,
                MediaStore.MediaColumns.WIDTH,
                MediaStore.MediaColumns.HEIGHT,
                MediaStore.MediaColumns.ORIENTATION,
                MediaStore.MediaColumns.MIME_TYPE,
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.RELATIVE_PATH,
            )
    }
}
