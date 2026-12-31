package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId

/** A visible item of the library. [relativePath] is exactly what the system gave. */
internal data class MoveSource(
    val id: MediaId,
    val isVideo: Boolean,
    val folder: FolderId?,
    val relativePath: String?,
)

/** A folder that the library shows. [member] is one item inside it. */
internal data class MoveFolder(
    val id: FolderId,
    val relativePath: String?,
    val member: MediaId,
)

internal data class MoveTargets(val current: FolderId?, val targets: List<FolderId>)

/** What the library shows. Passed in for one call, because this package may not read it itself. */
internal interface MoveCatalog {
    fun source(id: MediaId): MoveSource?

    fun folders(): List<MoveFolder>
}

/** Where the system can move an item directly, within its own storage. */
internal object MoveTargetRules {
    const val PRIMARY_VOLUME = "external_primary"
    private const val ANDROID_11 = 30
    private val PHOTO_TOPS = setOf("dcim", "pictures")
    private val VIDEO_TOPS = PHOTO_TOPS + "movies"

    fun targets(sdkInt: Int, source: MoveSource, folders: List<MoveFolder>): MoveTargets =
        MoveTargets(source.folder, folders.filter { allows(sdkInt, source, it) }.map { it.id }.distinct())

    fun allows(sdkInt: Int, source: MoveSource, target: MoveFolder): Boolean {
        val volume = source.id.volumeName
        if (target.id.volumeName != volume) return false
        if (target.id == source.folder) return false
        val targetPath = normalise(target.relativePath) ?: return false
        val targetTop = top(targetPath)
        if (targetTop == "android") return false
        val sourcePath = normalise(source.relativePath)
        if (sourcePath != null && sourcePath.equals(targetPath, ignoreCase = true)) return false
        if (sdkInt < ANDROID_11) return volume == PRIMARY_VOLUME
        if (sourcePath != null && top(sourcePath) == "android") return false
        return targetTop in if (source.isVideo) VIDEO_TOPS else PHOTO_TOPS
    }

    /** "A/B/" form. Null for the storage root, a missing path and an unsafe one. */
    fun normalise(relativePath: String?): String? {
        val cleaned = relativePath?.trim('/') ?: return null
        if (cleaned.isBlank()) return null
        if (cleaned.split('/').any { it.isEmpty() || it == "." || it == ".." }) return null
        return "$cleaned/"
    }

    private fun top(path: String): String = path.substringBefore('/').lowercase()
}
