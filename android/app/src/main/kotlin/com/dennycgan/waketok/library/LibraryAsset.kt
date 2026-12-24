package com.dennycgan.waketok.library

import com.dennycgan.waketok.MediaId

data class LibraryAsset(
    val id: MediaId,
    val isVideo: Boolean,
    val timeMs: Long?,
)

data class LibraryCounts(
    val photos: Long,
    val videos: Long,
) {
    val all: Long = photos + videos
}
