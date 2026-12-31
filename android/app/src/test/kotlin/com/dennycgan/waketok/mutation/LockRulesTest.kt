package com.dennycgan.waketok.mutation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LockRulesTest {
    private val lock =
        LockRecord(
            maxId = 100,
            lockedAtSec = 1_000,
            libraryVersion = "v1",
            volumes = setOf("external_primary"),
            sizes = setOf(500L, 600L),
            lockedCount = 2,
        )

    private fun facts(
        id: Long = 101,
        volume: String = "external_primary",
        path: String = "/storage/emulated/0/DCIM/Camera/new.jpg",
        rowSize: Long? = 700,
        rowModifiedSec: Long? = 1_500,
        diskSize: Long? = rowSize,
        diskModifiedSec: Long? = rowModifiedSec,
    ) = FileFacts(id, volume, path, rowSize, rowModifiedSec, diskSize, diskModifiedSec)

    private fun refusal(
        facts: FileFacts?,
        lock: LockRecord? = this.lock,
        version: String? = "v1",
        nowSec: Long = 2_000,
    ) = LockRules.refusal(lock, facts, version, nowSec)

    @Test
    fun newFileIsAllowed() = assertNull(refusal(facts()))

    @Test
    fun idBelowTheHighestIsOld() = assertEquals(LockRule.OLD_ID, refusal(facts(id = 99)))

    @Test
    fun idEqualToTheHighestIsOld() = assertEquals(LockRule.OLD_ID, refusal(facts(id = 100)))

    @Test
    fun idJustAboveTheHighestIsNew() = assertNull(refusal(facts(id = 101)))

    @Test
    fun newIdWithOldModifiedTimeIsRefused() =
        assertEquals(LockRule.OLD_MODIFIED_TIME, refusal(facts(rowModifiedSec = 999)))

    @Test
    fun modifiedInTheSecondOfTheLockIsRefused() =
        assertEquals(LockRule.OLD_MODIFIED_TIME, refusal(facts(rowModifiedSec = 1_000)))

    @Test
    fun missingRowModifiedTimeIsRefused() =
        assertEquals(LockRule.NO_MODIFIED_TIME, refusal(facts(rowModifiedSec = null, diskModifiedSec = 1_500)))

    @Test
    fun missingDiskModifiedTimeIsRefused() =
        assertEquals(LockRule.NO_MODIFIED_TIME, refusal(facts(diskModifiedSec = null)))

    @Test
    fun zeroModifiedTimeIsRefused() =
        assertEquals(LockRule.NO_MODIFIED_TIME, refusal(facts(rowModifiedSec = 0)))

    @Test
    fun futureModifiedTimeIsRefused() =
        assertEquals(LockRule.FUTURE_MODIFIED_TIME, refusal(facts(rowModifiedSec = 2_001)))

    @Test
    fun modifiedNowIsAllowed() = assertNull(refusal(facts(rowModifiedSec = 2_000)))

    @Test
    fun sizeOfALockedFileIsRefused() =
        assertEquals(LockRule.KNOWN_SIZE, refusal(facts(rowSize = 600)))

    @Test
    fun volumeThatWasNotThereIsRefused() =
        assertEquals(LockRule.VOLUME_NOT_LOCKED, refusal(facts(volume = "1234-abcd")))

    @Test
    fun differentDiskSizeIsRefused() =
        assertEquals(LockRule.DISK_SIZE_DIFFERS, refusal(facts(diskSize = 701)))

    @Test
    fun differentDiskTimeIsRefusedWithoutTolerance() =
        assertEquals(LockRule.DISK_TIME_DIFFERS, refusal(facts(diskModifiedSec = 1_501)))

    @Test
    fun unreadableFileIsRefused() =
        assertEquals(LockRule.UNREADABLE, refusal(facts(diskSize = null)))

    @Test
    fun missingRowSizeIsRefused() =
        assertEquals(LockRule.UNREADABLE, refusal(facts(rowSize = null, diskSize = 700)))

    @Test
    fun pathWithParentStepsIsRefused() =
        assertEquals(
            LockRule.UNREADABLE,
            refusal(facts(path = "/storage/emulated/0/WakeTokTest/../DCIM/old.jpg")),
        )

    @Test
    fun missingRowIsRefused() = assertEquals(LockRule.NOT_FOUND, refusal(null))

    @Test
    fun missingLockIsRefused() = assertEquals(LockRule.NO_LOCK, refusal(facts(), lock = null))

    @Test
    fun changedLibraryVersionIsRefused() =
        assertEquals(LockRule.LIBRARY_CHANGED, refusal(facts(), version = "v2"))

    @Test
    fun unknownLibraryVersionIsRefused() =
        assertEquals(LockRule.LIBRARY_CHANGED, refusal(facts(), version = null))

    // WakeTokTest is not an exception: a file that was there at lock time is refused.
    private fun oldFileAt(path: String) = refusal(facts(id = 5, path = path, rowSize = 500, rowModifiedSec = 10))

    @Test
    fun testFolderPhotoIsRefusedWhenOld() =
        assertEquals(LockRule.OLD_ID, oldFileAt("/storage/emulated/0/Pictures/WakeTokTest/a.jpg"))

    @Test
    fun testFolderVideoIsRefusedWhenOld() =
        assertEquals(LockRule.OLD_ID, oldFileAt("/storage/emulated/0/Movies/WakeTokTest/a.mp4"))

    @Test
    fun testFolderNestedPathIsRefusedWhenOld() =
        assertEquals(LockRule.OLD_ID, oldFileAt("/storage/emulated/0/WakeTokTest/sub/a.jpg"))

    @Test
    fun similarFolderNamesStillRefuseOldIds() {
        for (folder in listOf("WakeTokTest2", "MyWakeTokTest", "waketoktest", "WAKETOKTEST", "WakeTokTest ")) {
            assertEquals(folder, LockRule.OLD_ID, oldFileAt("/storage/emulated/0/Pictures/$folder/a.jpg"))
        }
    }

    @Test
    fun fileNamedLikeTheTestFolderIsNotInIt() =
        assertEquals(LockRule.OLD_ID, oldFileAt("/storage/emulated/0/Pictures/WakeTokTest"))

    @Test
    fun testFolderStillNeedsTheCommonChecks() {
        val path = "/storage/emulated/0/Pictures/WakeTokTest/a.jpg"
        assertEquals(LockRule.VOLUME_NOT_LOCKED, refusal(facts(path = path, volume = "1234-abcd")))
        assertEquals(LockRule.DISK_SIZE_DIFFERS, refusal(facts(path = path, diskSize = 1)))
        assertEquals(LockRule.DISK_TIME_DIFFERS, refusal(facts(path = path, diskModifiedSec = 1)))
        assertEquals(LockRule.LIBRARY_CHANGED, refusal(facts(path = path), version = "v2"))
        assertEquals(LockRule.NO_LOCK, refusal(facts(path = path), lock = null))
    }
}
