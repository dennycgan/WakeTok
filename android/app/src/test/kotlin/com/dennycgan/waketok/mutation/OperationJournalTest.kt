package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.MediaId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class OperationJournalTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val source = "/storage/emulated/0/Pictures/WakeTokTest/a = b #1.jpg"
    private val target = "/storage/emulated/0/Movies/WakeTokTest/a = b #1.jpg"
    private val entry =
        JournalEntry(
            kind = OperationKind.MOVE_PATH,
            step = Step.NAME_RESERVED,
            source = MediaId("external_primary", 101),
            sourceIsVideo = false,
            sourcePath = source,
            sourceSize = 700,
            sourceModifiedSec = 1_500,
            sourceModifiedMs = 1_500_123,
            sourceInode = 7,
            libraryVersion = "820:abc",
            targetPath = target,
            placeholderInode = 8,
            temp = MediaId("1234-abcd", 102),
        )

    @Test
    fun entrySurvivesARoundTrip() {
        val journal = OperationJournal(PrivateRecords(temp.root))
        assertNull(journal.read())
        assertEquals(entry, journal.save(entry))
        assertEquals(entry, journal.read())
        journal.clear()
        assertNull(journal.read())
    }

    @Test
    fun entryWithoutTargetSurvivesARoundTrip() {
        val journal = OperationJournal(PrivateRecords(temp.root))
        val short = entry.copy(targetPath = null, placeholderInode = null, temp = null)
        journal.save(short)
        assertEquals(short, journal.read())
    }

    private fun repair(
        rowPath: String? = source,
        targetHasRow: Boolean = false,
        target: DiskFile? = DiskFile(7, 700, 1_500, 1_500_000),
        sourceExists: Boolean = false,
    ) = RepairRules.refusal(entry, rowPath, targetHasRow, target, sourceExists)

    @Test
    fun unfinishedUpdateMayBeCompleted() = assertNull(repair())

    @Test
    fun everyConditionOfTheRepairIsNeeded() {
        assertEquals(RepairRule.ROW_MISSING, repair(rowPath = null))
        assertEquals(RepairRule.ROW_ELSEWHERE, repair(rowPath = target))
        assertEquals(RepairRule.TARGET_HAS_ROW, repair(targetHasRow = true))
        assertEquals(RepairRule.TARGET_MISSING, repair(target = null))
        assertEquals(RepairRule.TARGET_IS_ANOTHER_FILE, repair(target = DiskFile(8, 700, 1_500, 0)))
        assertEquals(RepairRule.TARGET_IS_ANOTHER_FILE, repair(target = DiskFile(7, 0, 1_500, 0)))
        assertEquals(RepairRule.SOURCE_STILL_THERE, repair(sourceExists = true))
    }

    @Test
    fun numberedNamesKeepTheExtension() {
        assertEquals("a.jpg", MediaWriter.numbered("a.jpg", 0))
        assertEquals("a (1).jpg", MediaWriter.numbered("a.jpg", 1))
        assertEquals("x.avi (2).mp4", MediaWriter.numbered("x.avi.mp4", 2))
        assertEquals("noext (1)", MediaWriter.numbered("noext", 1))
        assertEquals(".hidden (1)", MediaWriter.numbered(".hidden", 1))
    }
}
