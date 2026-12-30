package com.dennycgan.waketok.mutation

/** An unpublished copy, as the media library reports it now. */
internal data class TempFacts(
    val id: Long,
    val owner: String?,
    val pending: Boolean?,
)

/** The empty file that holds a name on Android 10, as it is on disk now. */
internal data class PlaceholderFacts(
    val path: String,
    val inode: Long,
    val size: Long,
)

internal enum class ResidueRule {
    NOT_IN_JOURNAL,
    NOT_FOUND,
    NOT_OURS,
    ALREADY_PUBLISHED,
    NO_LOCK,
    OLD_ID,
    INODE_NOT_RECORDED,
    PATH_DIFFERS,
    INODE_DIFFERS,
    NOT_EMPTY,
}

/**
 * The only exception to the lock: leftovers of an operation of our own. A
 * published file never qualifies.
 */
internal object ResidueRules {
    fun tempRefusal(
        journalTempId: Long?,
        facts: TempFacts?,
        lock: LockRecord?,
        ownPackage: String,
    ): ResidueRule? {
        if (journalTempId == null) return ResidueRule.NOT_IN_JOURNAL
        if (facts == null) return ResidueRule.NOT_FOUND
        if (facts.id != journalTempId) return ResidueRule.NOT_IN_JOURNAL
        if (facts.owner != ownPackage) return ResidueRule.NOT_OURS
        // Unknown counts as published, so the file stays.
        if (facts.pending != true) return ResidueRule.ALREADY_PUBLISHED
        if (lock == null) return ResidueRule.NO_LOCK
        if (facts.id <= lock.maxId) return ResidueRule.OLD_ID
        return null
    }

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
