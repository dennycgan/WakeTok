package com.dennycgan.waketok.library

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.provider.MediaStore
import com.dennycgan.waketok.MediaId

class MediaLibrary(
    context: Context,
    private val sdkInt: Int = Build.VERSION.SDK_INT,
) {
    private val appContext = context.applicationContext
    private val resolver: ContentResolver = appContext.contentResolver

    fun totals(): LibraryCounts {
        var photos = 0L
        var videos = 0L
        for (volume in volumeNames()) {
            photos += countVolume(volume, isVideo = false)
            videos += countVolume(volume, isVideo = true)
        }
        return LibraryCounts(photos = photos, videos = videos)
    }

    fun listAll(): List<LibraryAsset> = sortLibraryAssets(queryAssets(true, true))

    fun listPhotos(): List<LibraryAsset> = sortLibraryAssets(queryAssets(true, false))

    fun listVideos(): List<LibraryAsset> = sortLibraryAssets(queryAssets(false, true))

    fun videoUri(id: MediaId): Uri =
        ContentUris.withAppendedId(collectionUri(id.volumeName, isVideo = true), id.id)

    fun exists(id: MediaId): Boolean {
        val volumes = volumeNames()
        if (id.volumeName !in volumes) {
            return false
        }
        return existsIn(id, isVideo = false) || existsIn(id, isVideo = true)
    }

    internal fun details(id: MediaId, signal: CancellationSignal): MediaDetails? {
        if (id.volumeName !in volumeNames()) return null
        val type = MediaStore.Files.FileColumns.MEDIA_TYPE
        query(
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
            if (!cursor.moveToFirst()) return null
            fun number(column: String) = longOrNull(cursor, cursor.getColumnIndex(column))
            val isVideo = cursor.getInt(cursor.getColumnIndexOrThrow(type)) ==
                MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO
            return MediaDetails(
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
            )
        }
    }

    private fun queryAssets(
        includePhotos: Boolean,
        includeVideos: Boolean,
    ): List<LibraryAsset> {
        val assets = ArrayList<LibraryAsset>()
        for (volume in volumeNames()) {
            if (includePhotos) {
                assets += queryVolume(volume, isVideo = false)
            }
            if (includeVideos) {
                assets += queryVolume(volume, isVideo = true)
            }
        }
        return assets
    }

    private fun countVolume(volume: String, isVideo: Boolean): Long {
        query(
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
        query(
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

    private fun existsIn(id: MediaId, isVideo: Boolean): Boolean {
        query(
            collectionUri(id.volumeName, isVideo),
            arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns._ID}=? AND (${LibraryQuery.selection(sdkInt)})",
            arrayOf(id.id.toString()),
        ).use { cursor ->
            return cursor.moveToFirst()
        }
    }

    private fun query(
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
            throw LibraryQueryException("Media library query failed")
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

    companion object {
        private val COUNT_PROJECTION = arrayOf(MediaStore.MediaColumns._ID)
        private val ASSET_PROJECTION =
            arrayOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DATE_TAKEN,
                MediaStore.MediaColumns.DATE_MODIFIED,
                MediaStore.MediaColumns.DATE_ADDED,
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
            )
    }
}
