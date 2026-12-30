package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.MediaId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OriginalChangeRulesTest {
    private val entry =
        JournalEntry(
            kind = OperationKind.COPY,
            step = Step.PUBLISHED,
            source = MediaId("external_primary", 9),
            sourceIsVideo = false,
            sourcePath = "/a/b.jpg",
            sourceSize = 100,
            sourceModifiedSec = 50,
            sourceModifiedMs = 50_500,
            sourceInode = 3,
            libraryVersion = "v1",
        )

    private fun check(
        diskMs: Long = 50_500,
        diskSec: Long = 50,
        rowSec: Long? = 50,
        size: Long = 100,
    ) = OriginalChangeRules.check(
        rowPath = entry.sourcePath,
        rowSize = size,
        rowModifiedSec = rowSec,
        disk = DiskFile(3, size, diskSec, diskMs),
        entry = entry,
        libraryVersion = "v1",
    )

    @Test
    fun unchanged() = assertNull(check())

    @Test
    fun diskMillisecondChangeIsSeen() =
        assertEquals("ORIGINAL_TIME_CHANGED", check(diskMs = 50_501))

    @Test
    fun rowSecondChangeIsSeen() =
        assertEquals("ORIGINAL_TIME_CHANGED", check(rowSec = 51))

    @Test
    fun sizeChangeIsSeen() =
        assertEquals("ORIGINAL_SIZE_CHANGED", check(size = 99))
}
