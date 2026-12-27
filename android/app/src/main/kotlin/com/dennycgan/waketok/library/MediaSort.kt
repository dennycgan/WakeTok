package com.dennycgan.waketok.library

fun sortLibraryAssets(assets: List<LibraryAsset>): List<LibraryAsset> {
    return assets.sortedWith(
        Comparator { left, right ->
            val leftTime = left.timeMs
            val rightTime = right.timeMs
            when {
                leftTime == null && rightTime == null -> compareIdentity(left, right)
                leftTime == null -> 1
                rightTime == null -> -1
                leftTime != rightTime -> rightTime.compareTo(leftTime)
                else -> compareIdentity(left, right)
            }
        },
    )
}

private fun compareIdentity(left: LibraryAsset, right: LibraryAsset): Int {
    val volume = right.id.volumeName.compareTo(left.id.volumeName)
    if (volume != 0) {
        return volume
    }
    return right.id.id.compareTo(left.id.id)
}
