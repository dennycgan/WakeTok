package com.dennycgan.waketok.library

import android.content.ContentUris
import android.content.Context
import android.net.Uri
import android.os.Build
import android.provider.MediaStore

data class LibraryItem(
    val volume: String,
    val mediaId: Long,
    val isVideo: Boolean,
)

data class LibraryCounts(
    val internalPhotos: Int,
    val internalVideos: Int,
    val sdPhotos: Int,
    val sdVideos: Int,
    val hasSdCard: Boolean,
)

class MediaStoreLibrary(private val context: Context) {
    fun queryCounts(): LibraryCounts {
        val volumes = volumes()
        val sdVolumes = volumes.sd
        return LibraryCounts(
            internalPhotos = count(volumes.internal, isVideo = false),
            internalVideos = count(volumes.internal, isVideo = true),
            sdPhotos = sdVolumes.sumOf { count(it, isVideo = false) },
            sdVideos = sdVolumes.sumOf { count(it, isVideo = true) },
            hasSdCard = sdVolumes.isNotEmpty(),
        )
    }

    fun listMedia(storage: String): List<LibraryItem> {
        val volumes = volumes()
        val selected =
            when (storage) {
                STORAGE_INTERNAL -> listOf(volumes.internal)
                STORAGE_SD -> volumes.sd
                else -> emptyList()
            }
        val items = ArrayList<LibraryItem>()
        for (volume in selected) {
            items += queryItems(volume, isVideo = false)
            items += queryItems(volume, isVideo = true)
        }
        return items
    }

    fun contentUri(volume: String, mediaId: Long, isVideo: Boolean): Uri {
        val base =
            if (isVideo) {
                MediaStore.Video.Media.getContentUri(volume)
            } else {
                MediaStore.Images.Media.getContentUri(volume)
            }
        return ContentUris.withAppendedId(base, mediaId)
    }

    private fun count(volume: String, isVideo: Boolean): Int {
        return queryItems(volume, isVideo).size
    }

    private fun queryItems(volume: String, isVideo: Boolean): List<LibraryItem> {
        val uri =
            if (isVideo) {
                MediaStore.Video.Media.getContentUri(volume)
            } else {
                MediaStore.Images.Media.getContentUri(volume)
            }
        val items = ArrayList<LibraryItem>()
        context.contentResolver.query(
            uri,
            arrayOf(MediaStore.MediaColumns._ID),
            workingSetSelection(),
            null,
            null,
        )?.use { cursor ->
            val idIndex = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            while (cursor.moveToNext()) {
                items +=
                    LibraryItem(
                        volume = volume,
                        mediaId = cursor.getLong(idIndex),
                        isVideo = isVideo,
                    )
            }
        }
        return items
    }

    private fun workingSetSelection(): String {
        return if (Build.VERSION.SDK_INT >= 30) {
            "${MediaStore.MediaColumns.IS_PENDING}=0 AND ${MediaStore.MediaColumns.IS_TRASHED}=0"
        } else {
            "${MediaStore.MediaColumns.IS_PENDING}=0"
        }
    }

    private fun volumes(): VolumeSet {
        val internal = MediaStore.VOLUME_EXTERNAL_PRIMARY
        if (Build.VERSION.SDK_INT < 30) {
            return VolumeSet(internal = internal, sd = emptyList())
        }
        val sd =
            MediaStore.getExternalVolumeNames(context)
                .filter { it != internal && it != MediaStore.VOLUME_EXTERNAL }
                .sorted()
        return VolumeSet(internal = internal, sd = sd)
    }

    private data class VolumeSet(val internal: String, val sd: List<String>)

    companion object {
        const val STORAGE_INTERNAL = "internal"
        const val STORAGE_SD = "sd"
    }
}
