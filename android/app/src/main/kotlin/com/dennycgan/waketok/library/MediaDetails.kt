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
    /** MediaStore [MediaStore.MediaColumns.DISPLAY_NAME]; may be null or blank. */
    val displayName: String?,
    /**
     * MediaStore [MediaStore.MediaColumns.RELATIVE_PATH] as stored (often with a
     * trailing slash). Null when the column is missing; root items may be `/`.
     */
    val relativePath: String?,
)
