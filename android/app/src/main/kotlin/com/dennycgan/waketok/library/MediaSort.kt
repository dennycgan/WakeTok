package com.dennycgan.waketok.library

import com.dennycgan.waketok.MediaId

fun sortLibraryAssets(assets: List<LibraryAsset>): List<LibraryAsset> {
    return assets.sortedWith(
        Comparator { left, right ->
            compareLibraryOrder(left.timeMs, left.id, right.timeMs, right.id)
        },
    )
}

internal fun compareLibraryOrder(
    leftTimeMs: Long?,
    leftId: MediaId,
    rightTimeMs: Long?,
    rightId: MediaId,
): Int {
    return when {
        leftTimeMs == null && rightTimeMs == null -> compareMediaIdentity(leftId, rightId)
        leftTimeMs == null -> 1
        rightTimeMs == null -> -1
        leftTimeMs != rightTimeMs -> rightTimeMs.compareTo(leftTimeMs)
        else -> compareMediaIdentity(leftId, rightId)
    }
}

private fun compareMediaIdentity(left: MediaId, right: MediaId): Int {
    val volume = right.volumeName.compareTo(left.volumeName)
    if (volume != 0) {
        return volume
    }
    return right.id.compareTo(left.id)
}
