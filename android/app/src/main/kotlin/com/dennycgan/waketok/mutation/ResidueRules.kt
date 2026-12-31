package com.dennycgan.waketok.mutation

/** The empty file that holds a name on Android 10, as it is on disk now. */
internal data class PlaceholderFacts(
    val path: String,
    val inode: Long,
    val size: Long,
)

internal enum class ResidueRule {
    NOT_IN_JOURNAL,
    NOT_FOUND,
    INODE_NOT_RECORDED,
    PATH_DIFFERS,
    INODE_DIFFERS,
    NOT_EMPTY,
}

/**
 * The only exception to the lock: the empty file that an operation of our own
 * created to hold a name. A file with content never qualifies.
 */
internal object ResidueRules {
    fun placeholderRefusal(
        journalPath: String?,
        journalInode: Long?,
        facts: PlaceholderFacts?,
    ): ResidueRule? {
        if (journalPath == null) return ResidueRule.NOT_IN_JOURNAL
        if (journalInode == null) return ResidueRule.INODE_NOT_RECORDED
        if (facts == null) return ResidueRule.NOT_FOUND
        if (facts.path != journalPath) return ResidueRule.PATH_DIFFERS
        if (facts.inode != journalInode) return ResidueRule.INODE_DIFFERS
        if (facts.size != 0L) return ResidueRule.NOT_EMPTY
        return null
    }
}
