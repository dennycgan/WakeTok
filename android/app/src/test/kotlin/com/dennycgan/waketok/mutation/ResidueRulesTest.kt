package com.dennycgan.waketok.mutation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ResidueRulesTest {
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
