package com.dennycgan.waketok.mutation

/**
 * What is left of the original after a delete or a copy. Callers must not treat
 * a missing storage as "both gone".
 */
internal object RemainsRules {
    /** Null when the file and the row are both gone and the storage is present. */
    fun check(volumePresent: Boolean, fileExists: Boolean, rowExists: Boolean): String? {
        if (!volumePresent) return "UNABLE_TO_CONFIRM"
        return when {
            fileExists && rowExists -> "FILE_AND_ROW_REMAIN"
            fileExists -> "FILE_REMAINS"
            rowExists -> "ROW_REMAINS"
            else -> null
        }
    }
}
