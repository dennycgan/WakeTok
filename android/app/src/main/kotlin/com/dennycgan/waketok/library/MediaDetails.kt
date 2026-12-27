package com.dennycgan.waketok.library

import android.net.Uri

internal data class MediaDetails(
    val uri: Uri,
    val isVideo: Boolean,
    val timeMs: Long?,
    val sizeBytes: Long?,
    val durationMs: Long?,
    val width: Int?,
    val height: Int?,
    val orientation: Int?,
    val mimeType: String?,
)
