package com.dennycgan.waketok.mutation

/** Whether the original on disk and in the row still matches the journal. */
internal object OriginalChangeRules {
    fun check(
        rowPath: String?,
        rowSize: Long?,
        rowModifiedSec: Long?,
        disk: DiskFile?,
        entry: JournalEntry,
        libraryVersion: String?,
    ): String? {
        if (rowPath == null) return "ORIGINAL_ROW_MISSING"
        if (disk == null) return "ORIGINAL_MISSING"
        return when {
            rowPath != entry.sourcePath -> "ORIGINAL_MOVED"
            libraryVersion == null || libraryVersion != entry.libraryVersion -> "LIBRARY_CHANGED"
            disk.size != entry.sourceSize || rowSize != entry.sourceSize -> "ORIGINAL_SIZE_CHANGED"
            // Disk to the millisecond; the media library only stores whole seconds.
            disk.modifiedMs != entry.sourceModifiedMs -> "ORIGINAL_TIME_CHANGED"
            rowModifiedSec != entry.sourceModifiedSec -> "ORIGINAL_TIME_CHANGED"
            else -> null
        }
    }
}
