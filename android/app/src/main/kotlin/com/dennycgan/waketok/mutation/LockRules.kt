package com.dennycgan.waketok.mutation

/** A folder with exactly this name marks files that were made for the test. */
internal const val TEST_FOLDER = "WakeTokTest"

/** What was in the media library when the lock was set. */
internal data class LockRecord(
    val maxId: Long,
    val lockedAtSec: Long,
    val libraryVersion: String,
    val volumes: Set<String>,
    val sizes: Set<Long>,
    val lockedCount: Int,
)

/** One media library row and the file it points at, both read just before the check. */
internal data class FileFacts(
    val id: Long,
    val volume: String,
    val path: String,
    val rowSize: Long?,
    val rowModifiedSec: Long?,
    val diskSize: Long?,
    val diskModifiedSec: Long?,
)

/** The rule that refused a write. Every refusal names exactly one. */
internal enum class LockRule {
    NO_LOCK,
    LIBRARY_CHANGED,
    NOT_FOUND,
    VOLUME_NOT_LOCKED,
    UNREADABLE,
    NO_MODIFIED_TIME,
    DISK_SIZE_DIFFERS,
    DISK_TIME_DIFFERS,
    OLD_ID,
    OLD_MODIFIED_TIME,
    FUTURE_MODIFIED_TIME,
    KNOWN_SIZE,
}

internal object LockRules {
    /** Returns null when the file may be changed, otherwise the first rule that refuses it. */
    fun refusal(
        lock: LockRecord?,
        facts: FileFacts?,
        libraryVersion: String?,
        nowSec: Long,
    ): LockRule? {
        if (lock == null) return LockRule.NO_LOCK
        if (libraryVersion == null || libraryVersion != lock.libraryVersion) {
            return LockRule.LIBRARY_CHANGED
        }
        if (facts == null) return LockRule.NOT_FOUND
        if (facts.volume !in lock.volumes) return LockRule.VOLUME_NOT_LOCKED
        if (!isPlainAbsolutePath(facts.path)) return LockRule.UNREADABLE
        if (facts.diskSize == null || facts.rowSize == null) return LockRule.UNREADABLE
        if (facts.diskModifiedSec == null || facts.rowModifiedSec == null ||
            facts.diskModifiedSec <= 0 || facts.rowModifiedSec <= 0
        ) {
            return LockRule.NO_MODIFIED_TIME
        }
        if (facts.diskSize != facts.rowSize) return LockRule.DISK_SIZE_DIFFERS
        if (facts.diskModifiedSec != facts.rowModifiedSec) return LockRule.DISK_TIME_DIFFERS
        if (isInTestFolder(facts.path)) return null

        if (facts.id <= lock.maxId) return LockRule.OLD_ID
        // Whole seconds: a file changed in the same second as the lock counts as old.
        if (facts.diskModifiedSec <= lock.lockedAtSec) return LockRule.OLD_MODIFIED_TIME
        if (facts.diskModifiedSec > nowSec) return LockRule.FUTURE_MODIFIED_TIME
        if (facts.diskSize in lock.sizes) return LockRule.KNOWN_SIZE
        return null
    }

    /** Only a folder counts, never the file name, and only the exact spelling. */
    fun isInTestFolder(path: String): Boolean = path.split('/').dropLast(1).any { it == TEST_FOLDER }

    fun isPlainAbsolutePath(path: String): Boolean =
        path.startsWith("/") && path.split('/').none { it == ".." || it == "." }
}
