package com.dennycgan.waketok.mutation

/**
 * What is left of the original after a delete. Callers must not treat a missing
 * storage as "both gone".
 */
internal enum class RemainsRule {
    /** The storage that held the file is no longer mounted. */
    UNABLE_TO_CONFIRM,

    /** File and library row are both still there. */
    FILE_AND_ROW_REMAIN,

    /** The file is still on disk; the row is gone. */
    FILE_REMAINS,

    /** The library row is still there; the file is gone. */
    ROW_REMAINS,
}

internal object RemainsRules {
    /** Null when the file and the row are both gone and the storage is present. */
    fun check(volumePresent: Boolean, fileExists: Boolean, rowExists: Boolean): RemainsRule? {
        if (!volumePresent) return RemainsRule.UNABLE_TO_CONFIRM
        return when {
            fileExists && rowExists -> RemainsRule.FILE_AND_ROW_REMAIN
            fileExists -> RemainsRule.FILE_REMAINS
            rowExists -> RemainsRule.ROW_REMAINS
            else -> null
        }
    }
}
