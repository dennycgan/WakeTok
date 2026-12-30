package com.dennycgan.waketok.mutation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ResidueRulesTest {
    private val own = "com.example.own"
    private val lock = LockRecord(100, 1_000, "v1", setOf("external_primary"), emptySet(), 0)

    private fun temp(
        journalId: Long? = 101,
        facts: TempFacts? = TempFacts(101, own, true),
        lock: LockRecord? = this.lock,
    ) = ResidueRules.tempRefusal(journalId, facts, lock, own)

    @Test
    fun ownUnpublishedCopyMayBeRemoved() = assertNull(temp())

    @Test
    fun copyMustBeInTheJournal() {
        assertEquals(ResidueRule.NOT_IN_JOURNAL, temp(journalId = null))
        assertEquals(ResidueRule.NOT_IN_JOURNAL, temp(journalId = 102))
    }

    @Test
    fun copyMustBeOurs() {
        assertEquals(ResidueRule.NOT_OURS, temp(facts = TempFacts(101, "com.example.other", true)))
        assertEquals(ResidueRule.NOT_OURS, temp(facts = TempFacts(101, null, true)))
    }

    @Test
    fun publishedCopyStays() {
        assertEquals(ResidueRule.ALREADY_PUBLISHED, temp(facts = TempFacts(101, own, false)))
        assertEquals(ResidueRule.ALREADY_PUBLISHED, temp(facts = TempFacts(101, own, null)))
    }

    @Test
    fun copyMustBeNewerThanTheLock() =
        assertEquals(ResidueRule.OLD_ID, temp(journalId = 100, facts = TempFacts(100, own, true)))

    @Test
    fun copyNeedsALock() = assertEquals(ResidueRule.NO_LOCK, temp(lock = null))

    @Test
    fun missingCopyIsReported() = assertEquals(ResidueRule.NOT_FOUND, temp(facts = null))

    private val path = "/storage/emulated/0/Pictures/WakeTokTest/a.jpg"

    private fun placeholder(
        journalPath: String? = path,
        journalInode: Long? = 7,
        facts: PlaceholderFacts? = PlaceholderFacts(path, 7, 0),
    ) = ResidueRules.placeholderRefusal(journalPath, journalInode, facts)

    @Test
    fun ownEmptyPlaceholderMayBeRemoved() = assertNull(placeholder())

    @Test
    fun placeholderMustBeInTheJournal() =
        assertEquals(ResidueRule.NOT_IN_JOURNAL, placeholder(journalPath = null))

    @Test
    fun placeholderWithoutRecordedInodeStays() =
        assertEquals(ResidueRule.INODE_NOT_RECORDED, placeholder(journalInode = null))

    @Test
    fun otherPathStays() =
        assertEquals(ResidueRule.PATH_DIFFERS, placeholder(journalPath = "/storage/emulated/0/b.jpg"))

    @Test
    fun otherFileAtTheSamePathStays() =
        assertEquals(ResidueRule.INODE_DIFFERS, placeholder(facts = PlaceholderFacts(path, 8, 0)))

    @Test
    fun placeholderWithContentStays() =
        assertEquals(ResidueRule.NOT_EMPTY, placeholder(facts = PlaceholderFacts(path, 7, 1)))

    @Test
    fun missingPlaceholderIsReported() =
        assertEquals(ResidueRule.NOT_FOUND, placeholder(facts = null))
}
