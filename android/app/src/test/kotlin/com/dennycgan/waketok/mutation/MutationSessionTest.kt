package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MutationSessionTest {
    @get:Rule
    val temp = TemporaryFolder()

    private lateinit var media: FakeMedia
    private lateinit var session: MutationSession
    private lateinit var camera: FolderId
    private lateinit var trips: FolderId
    private lateinit var old: MediaId
    private lateinit var photo: MediaId
    private val dir get() = File(temp.root, "mutation")
    private val locks get() = LockStore(PrivateRecords(dir))
    private val journal get() = OperationJournal(PrivateRecords(dir))

    @Before
    fun setUp() = setUp(30)

    private fun setUp(sdk: Int) {
        dir.deleteRecursively()
        media = FakeMedia(sdk)
        camera = media.folder(1, "DCIM/Camera/")
        trips = media.folder(2, "Pictures/Trips/")
        old = media.add(10, "DCIM/Camera/")
        session = media.session(dir)
        prepare()
        media.now = 2_000
        photo = media.add(20, "DCIM/Camera/", "secret.jpg")
        media.now = 3_000
    }

    private fun prepare(access: Boolean = true) = runBlocking { session.prepare { access }.join() }

    private fun start(id: MediaId? = photo, folder: FolderId? = trips) = session.startMove(id, folder, media) { true }

    private fun await(handle: MoveHandle) = runBlocking { withTimeout(5_000) { handle.result.await() } }

    private fun move(id: MediaId? = photo, folder: FolderId? = trips): MoveOutcome {
        val handle = start(id, folder)
        if (runBlocking { withTimeout(5_000) { handle.confirmation.await() } } != null) handle.allow()
        return await(handle)
    }

    private fun recover(abandon: Boolean = false) = runBlocking { session.finishInterrupted(abandon) }

    private fun failed(failure: MoveFailure) = MoveOutcome.Failed(failure)

    private val unknown = failed(MoveFailure.UNKNOWN)

    // Lock

    @Test
    fun oneInstancePerProcess() {
        val holder = ProcessSingleton<MutationSession>()
        assertSame(holder.get { media.session(dir) }, holder.get { media.session(dir) })
    }

    @Test
    fun noLockWithoutAccessAndMovesAreRefused() {
        dir.deleteRecursively()
        prepare(access = false)
        assertNull(locks.read())
        assertEquals(unknown, move())
        assertTrue(media.logs.any { "NO_LOCK" in it })
        assertTrue(media.writes.isEmpty())
    }

    @Test
    fun lockIsSetOnceAndLogged() {
        val first = locks.read()!!
        prepare()
        assertEquals(first, locks.read())
        assertEquals(1, media.snapshots)
        assertTrue(media.logs.any { it.startsWith("lock set count=1 maxId=10 volumes=1 ms=") })
    }

    @Test
    fun missingDamagedOrOutdatedLockIsSetAgain() {
        File(dir, "lock").delete()
        prepare()
        assertEquals(20L, locks.read()!!.maxId)

        media.add(30, "DCIM/Camera/")
        File(dir, "lock").writeText("maxId=1\n")
        assertEquals(unknown, move())
        prepare()
        assertEquals(30L, locks.read()!!.maxId)

        media.add(40, "DCIM/Camera/")
        media.version = "v2"
        assertEquals(unknown, move())
        prepare()
        assertEquals("v2", locks.read()!!.libraryVersion)
        assertEquals(40L, locks.read()!!.maxId)
    }

    @Test
    fun failedOrEmptyLockingLeavesNoLock() {
        dir.deleteRecursively()
        media.snapshotFails = true
        prepare()
        assertNull(locks.read())
        media.snapshotFails = false
        media.mounted.clear()
        prepare()
        assertNull(locks.read())
        assertFalse(media.logs.any { "/storage" in it })
    }

    @Test
    fun lockedFileIsRefusedWithoutDialog() {
        for (sdk in listOf(29, 30)) {
            setUp(sdk)
            assertEquals(unknown, move(old))
            assertTrue(media.writes.isEmpty())
            assertTrue(media.logs.any { "rule=OLD_ID" in it })
            assertNull(journal.read())
        }
    }

    @Test
    fun writerChecksTheLockItself() {
        val records = PrivateRecords(dir)
        val writer = MediaWriter(media, media, LockStore(records), OperationJournal(records))
        val target = MoveTarget(PRIMARY, "Pictures/Trips/")
        for (
            call in listOf<() -> Unit>(
                { writer.writeRequest(old) },
                { writer.moveRow(old, target) },
                { writer.deleteRequest(old) },
                { writer.deleteRow(old) },
            )
        ) {
            try {
                call()
                throw AssertionError("Not refused")
            } catch (refusal: LockRefusal) {
                assertEquals(LockRule.OLD_ID, refusal.rule)
            }
        }
        assertTrue(media.writes.isEmpty())
    }

    // Checks

    @Test
    fun checksRunInOrder() {
        val gone = FolderId(PRIMARY, 99)
        val download = media.folder(3, "Download/")
        assertEquals(failed(MoveFailure.UNAUTHORIZED), await(session.startMove(photo, trips, media) { false }))
        assertEquals(failed(MoveFailure.ASSET_UNAVAILABLE), move(MediaId(PRIMARY, 77), gone))
        assertEquals(failed(MoveFailure.ASSET_UNAVAILABLE), move(null))
        assertEquals(failed(MoveFailure.ALBUM_UNAVAILABLE), move(folder = gone))
        assertEquals(failed(MoveFailure.ALBUM_UNAVAILABLE), move(folder = null))
        media.missingFolders += "${media.root()}/Download"
        assertEquals(failed(MoveFailure.ALBUM_UNAVAILABLE), move(folder = download))
        media.missingFolders.clear()
        assertEquals(failed(MoveFailure.ALBUM_NOT_WRITABLE), move(folder = download))
        assertEquals(failed(MoveFailure.ALBUM_NOT_WRITABLE), move(folder = camera))
        assertEquals(failed(MoveFailure.ALBUM_NOT_WRITABLE), move(folder = media.folder(4, "/")))
        assertTrue(media.writes.isEmpty())
    }

    @Test
    fun folderMissingOnDiskIsUnavailable() {
        for (sdk in listOf(29, 30)) {
            setUp(sdk)
            media.missingFolders += "${media.root()}/Pictures/Trips"
            assertEquals(failed(MoveFailure.ALBUM_UNAVAILABLE), move())
            assertTrue(media.writes.isEmpty())
        }
    }

    @Test
    fun targetsComeFromTheLibrary() = runBlocking {
        media.folder(3, "Download/")
        assertEquals(MoveTargets(camera, listOf(trips)), session.listTargets(photo, media))
    }

    // Android 11

    @Test
    fun rowMoveSucceeds() {
        media.onWrite = { assertEquals(OperationKind.MOVE_ROW, journal.read()!!.kind) }
        assertEquals(MoveOutcome.Moved(photo, null), move())
        assertEquals("${media.root()}/Pictures/Trips/secret.jpg", media.pathOf(photo))
        assertEquals(listOf("request", "move"), media.writes)
        assertEquals("image/jpeg", media.lastType)
        assertNull(journal.read())
    }

    @Test
    fun renamedFileReportsTheWholeName() {
        for (sdk in listOf(29, 30)) {
            setUp(sdk)
            media.add(21, "Pictures/Trips/", "secret.jpg")
            assertEquals(MoveOutcome.Moved(photo, "secret (1).jpg"), move())
        }
    }

    @Test
    fun denyCancelsAndClears() {
        val handle = start()
        assertEquals(Step.STARTED, journal.read()!!.step)
        handle.deny()
        handle.allow()
        assertEquals(failed(MoveFailure.CANCELLED), await(handle))
        assertEquals(listOf("request"), media.writes)
        assertNull(journal.read())
    }

    @Test
    fun fileChangedDuringDialogIsRefused() {
        val handle = start()
        val path = media.pathOf(photo)
        media.files[path] = media.files.getValue(path).copy(size = 5)
        handle.allow()
        assertEquals(unknown, await(handle))
        assertEquals(listOf("request"), media.writes)
        assertTrue(media.logs.any { "DISK_SIZE_DIFFERS" in it })
        assertNull(journal.read())
    }

    @Test
    fun folderRemovedDuringDialogIsUnavailable() {
        val handle = start()
        media.missingFolders += "${media.root()}/Pictures/Trips"
        handle.allow()
        assertEquals(failed(MoveFailure.ALBUM_UNAVAILABLE), await(handle))
        assertEquals(listOf("request"), media.writes)
    }

    @Test
    fun reportedSuccessWithoutMoveFails() {
        media.moveIgnored = true
        assertEquals(unknown, move())
        assertNull(journal.read())
    }

    @Test
    fun unreadableResultFails() {
        media.readable = false
        assertEquals(unknown, move())
    }

    @Test
    fun runningMoveBlocksAnotherAndRecovery() {
        val handle = start()
        assertEquals(unknown, move())
        assertEquals(Recovery.SKIPPED, recover())
        prepare()
        assertEquals(photo, journal.read()!!.source)
        handle.allow()
        assertEquals(MoveOutcome.Moved(photo, null), await(handle))
        assertFalse(session.isMoving)
    }

    // Android 10

    @Test
    fun pathMoveRecordsEachStepFirst() {
        setUp(29)
        val seen = mutableListOf<Step>()
        media.onWrite = { seen += journal.read()!!.step }
        assertEquals(MoveOutcome.Moved(photo, null), move())
        assertEquals(listOf("create", "rename", "row"), media.writes)
        assertEquals(listOf(Step.STARTED, Step.NAME_RESERVED, Step.PATH_CHANGED), seen)
        assertNull(journal.read())
        assertTrue("legacyStorage=true" in media.logs)
    }

    @Test
    fun pathMoveNeedsLegacyStorage() {
        setUp(29)
        media.legacy = false
        prepare()
        assertEquals(unknown, move())
        assertTrue("legacyStorage=false" in media.logs)
        assertTrue(media.writes.isEmpty())
    }

    @Test
    fun errorBeforeThePathChangeLeavesNothing() {
        setUp(29)
        val before = media.files.toMap()
        media.createFails = true
        assertEquals(unknown, move())
        media.createFails = false
        media.renameFails = true
        assertEquals(unknown, move())
        assertEquals(before, media.files)
        assertNull(journal.read())
        assertFalse(media.logs.any { "/storage" in it || "secret" in it })
    }

    @Test
    fun errorAfterThePathChangeIsRecovered() {
        setUp(29)
        media.onWrite = { if (it == "row") media.rowUpdateFails = media.writes.count { w -> w == "row" } == 1 }
        assertEquals(MoveOutcome.Moved(photo, null), move())
        assertNull(journal.read())
    }

    @Test
    fun failedRecoveryAfterThePathChangeKeepsTheRecord() {
        setUp(29)
        media.rowUpdateFails = true
        media.rescanWorks = false
        assertEquals(unknown, move())
        assertEquals(Step.PATH_CHANGED, journal.read()!!.step)
    }

    @Test
    fun abandoningBeforeTheNameIsReservedCancels() {
        setUp(29)
        val queue = TestQueue()
        session = media.session(dir, queue)
        val handle = start()
        assertTrue(handle.abandon())
        queue.drain()
        assertEquals(failed(MoveFailure.CANCELLED), await(handle))
        assertTrue(media.writes.isEmpty())
        assertNull(journal.read())
    }

    // Recovery

    private val target get() = "${media.root()}/Pictures/Trips/secret.jpg"

    private fun interrupt(moved: Boolean, kind: OperationKind = OperationKind.MOVE_PATH): JournalEntry {
        val source = media.pathOf(photo)
        val disk = media.files.getValue(source)
        media.files[target] = if (moved) media.files.remove(source)!! else DiskFile(900, 0, 0, 0)
        return journal.save(
            JournalEntry(kind, Step.NAME_RESERVED, photo, false, source, disk.size, disk.modifiedSec, disk.modifiedMs, disk.inode, "v1", target, 900),
        )
    }

    @Test
    fun nothingToRecover() = assertEquals(Recovery.NOTHING, recover())

    @Test
    fun unreadableRecordIsCleared() {
        File(dir, "journal").writeText("kind=MOVE_PATH\n")
        assertEquals(Recovery.CLEARED, recover())
        assertNull(journal.read())
    }

    @Test
    fun interruptedRowMoveIsOnlyCleared() {
        val entry = interrupt(moved = true, kind = OperationKind.MOVE_ROW)
        assertEquals(Recovery.CLEARED, recover())
        journal.save(entry)
        media.rows.remove(photo)
        assertEquals(Recovery.CLEARED, recover())
        assertTrue(media.writes.isEmpty())
        assertNull(journal.read())
    }

    @Test
    fun recordWithoutTargetIsCleared() {
        setUp(29)
        journal.save(interrupt(moved = false).copy(targetPath = null, placeholderInode = null))
        assertEquals(Recovery.CLEARED, recover())
        assertTrue(media.writes.isEmpty())
    }

    @Test
    fun notMovedRemovesOnlyOurEmptyPlaceholder() {
        setUp(29)
        interrupt(moved = false)
        assertEquals(Recovery.CLEARED, recover())
        assertFalse(target in media.files)

        interrupt(moved = false)
        media.files[target] = DiskFile(901, 0, 0, 0)
        assertEquals(Recovery.CLEARED, recover())
        assertTrue(target in media.files)

        interrupt(moved = false)
        media.files[target] = DiskFile(900, 5, 0, 0)
        assertEquals(Recovery.CLEARED, recover())
        assertTrue(target in media.files)
        assertNull(journal.read())
    }

    @Test
    fun missingFileIsCleared() {
        setUp(29)
        val entry = interrupt(moved = false)
        media.files.remove(entry.sourcePath)
        media.files.remove(target)
        assertEquals(Recovery.CLEARED, recover())
        assertTrue(media.logs.any { "FILE_NOT_FOUND" in it })
    }

    @Test
    fun movedFileGetsItsRowBack() {
        setUp(29)
        interrupt(moved = true)
        prepare()
        assertEquals(target, media.pathOf(photo))
        assertEquals(listOf("row"), media.writes)
        assertNull(journal.read())
    }

    @Test
    fun updatedRowNeedsNothing() {
        setUp(29)
        interrupt(moved = true)
        media.rows[photo] = media.rows.getValue(photo).copy(path = target)
        assertEquals(Recovery.FINISHED, recover())
        assertTrue(media.writes.isEmpty())
    }

    @Test
    fun missingRowIsRescannedAtTheTargetOnly() {
        setUp(29)
        interrupt(moved = true)
        media.rows.remove(photo)
        assertEquals(Recovery.FINISHED, recover())
        assertEquals(listOf("rescan:$target"), media.writes)
    }

    @Test
    fun twoRowsRescanTheTargetFirst() {
        setUp(29)
        val entry = interrupt(moved = true)
        val other = MediaId(PRIMARY, 500)
        media.rows[other] = media.rows.getValue(photo).copy(id = other, path = target)
        assertEquals(Recovery.FINISHED, recover())
        assertEquals(listOf("rescan:$target", "rescan:${entry.sourcePath}"), media.writes)
    }

    @Test
    fun failedRowUpdateFallsBackToRescan() {
        setUp(29)
        interrupt(moved = true)
        media.rowUpdateIgnored = true
        assertEquals(Recovery.FINISHED, recover())
    }

    private fun stuck() {
        setUp(29)
        interrupt(moved = true)
        media.rowUpdateFails = true
        media.rescanWorks = false
    }

    @Test
    fun stuckRecoveryIsKeptAtStartAndRetried() {
        stuck()
        prepare()
        assertEquals(photo, journal.read()!!.source)
        media.rescanFails = true
        session = media.session(dir)
        prepare()
        assertEquals(photo, journal.read()!!.source)
        media.rowUpdateFails = false
        session = media.session(dir)
        prepare()
        assertNull(journal.read())
        assertEquals(target, media.pathOf(photo))
    }

    @Test
    fun stuckRecoveryBeforeAMoveIsDroppedAndTheMoveGoesOn() {
        stuck()
        prepare()
        val next = media.add(30, "DCIM/Camera/")
        val left = media.files.getValue(target)
        media.onWrite = { if (it == "create") media.rowUpdateFails = false }
        assertEquals(MoveOutcome.Moved(next, null), move(next))
        assertTrue(media.logs.any { it.startsWith("recovery abandoned") })
        assertEquals(left, media.files[target])
        assertNull(journal.read())
    }

    @Test
    fun recoveryRunsBeforeLocking() {
        setUp(29)
        interrupt(moved = true)
        media.rows.remove(photo)
        File(dir, "lock").delete()
        prepare()
        assertEquals(1_000L, locks.read()!!.maxId)
    }

    // Permanent delete (Cap A5.3)

    private fun startDelete(id: MediaId? = photo) = session.startDelete(id) { true }

    private fun awaitDelete(handle: DeleteHandle) =
        runBlocking { withTimeout(5_000) { handle.result.await() } }

    private fun deleteAllowing(id: MediaId? = photo): DeleteOutcome {
        val handle = startDelete(id)
        val confirmation = runBlocking { withTimeout(5_000) { handle.confirmation.await() } }
        if (confirmation != null) {
            media.simulateSystemDeleted(id!!)
            handle.allow()
        }
        return awaitDelete(handle)
    }

    @Test
    fun deleteOnAndroid11RemovesFileAndRow() {
        val path = media.pathOf(photo)
        assertEquals(DeleteOutcome.Deleted, deleteAllowing())
        assertNull(media.rows[photo])
        assertNull(media.files[path])
        assertTrue(media.writes.contains("deleteRequest"))
        assertFalse(media.writes.contains("delete"))
        assertNull(journal.read())
        assertTrue(media.logs.any { it.startsWith("delete end result=DELETED") })
    }

    @Test
    fun deleteDenyLeavesFileAndReturnsCancelled() {
        val handle = startDelete()
        runBlocking { withTimeout(5_000) { handle.confirmation.await() } }
        handle.deny()
        assertEquals(DeleteOutcome.Failed(MoveFailure.CANCELLED), awaitDelete(handle))
        assertTrue(photo in media.rows)
        assertTrue(media.pathOf(photo) in media.files)
    }

    @Test
    fun deleteOnAndroid10UsesResolverDelete() {
        setUp(29)
        assertEquals(DeleteOutcome.Deleted, deleteAllowing())
        assertNull(media.rows[photo])
        assertTrue(media.writes.contains("delete"))
        assertFalse(media.writes.contains("deleteRequest"))
    }

    @Test
    fun deleteLockRefusalDoesNotShowDialog() {
        File(dir, "lock").delete()
        val handle = startDelete()
        assertNull(runBlocking { withTimeout(5_000) { handle.confirmation.await() } })
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(handle))
        assertFalse(media.writes.contains("deleteRequest"))
        assertTrue(photo in media.rows)
    }

    @Test
    fun deleteMissingAssetIsUnavailable() {
        assertEquals(
            DeleteOutcome.Failed(MoveFailure.ASSET_UNAVAILABLE),
            deleteAllowing(MediaId(PRIMARY, 999)),
        )
    }

    @Test
    fun deleteWithoutWriteIsUnauthorized() {
        assertEquals(
            DeleteOutcome.Failed(MoveFailure.UNAUTHORIZED),
            awaitDelete(session.startDelete(photo) { false }),
        )
    }

    @Test
    fun deleteWhenVolumeGoneIsUnknown() {
        val handle = startDelete()
        runBlocking { withTimeout(5_000) { handle.confirmation.await() } }
        media.mounted.clear()
        media.simulateSystemDeleted(photo)
        handle.allow()
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(handle))
    }

    @Test
    fun deleteSystemSaysSuccessButFileRemainsIsUnknown() {
        val handle = startDelete()
        runBlocking { withTimeout(5_000) { handle.confirmation.await() } }
        // Allow without removing — system lied.
        handle.allow()
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(handle))
        assertTrue(photo in media.rows)
    }

    @Test
    fun deleteRowGoneFileRemainsRescansAndFails() {
        setUp(29)
        media.deleteLeavesFile = true
        val path = media.pathOf(photo)
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(startDelete()))
        assertTrue(media.writes.any { it.startsWith("rescan:") })
        assertTrue(path in media.files)
        assertTrue(media.rows.values.any { it.path == path })
    }

    @Test
    fun deleteRowRemainsFileGoneDoesNotRescan() {
        setUp(29)
        media.deleteLeavesRow = true
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(startDelete()))
        assertFalse(media.writes.any { it.startsWith("rescan:") })
        assertTrue(photo in media.rows)
    }

    @Test
    fun moveWhileDeleteRunsIsRefused() {
        val deleting = startDelete()
        runBlocking { withTimeout(5_000) { deleting.confirmation.await() } }
        assertEquals(unknown, await(start()))
        media.simulateSystemDeleted(photo)
        deleting.allow()
        assertEquals(DeleteOutcome.Deleted, awaitDelete(deleting))
        val next = media.add(30, "DCIM/Camera/", "after.jpg")
        assertEquals(MoveOutcome.Moved(next, null), move(next))
    }

    @Test
    fun deleteWhileMoveRunsIsRefused() {
        val moving = start()
        runBlocking { withTimeout(5_000) { moving.confirmation.await() } }
        assertEquals(
            DeleteOutcome.Failed(MoveFailure.UNKNOWN),
            awaitDelete(startDelete()),
        )
        moving.allow()
        await(moving)
    }

    @Test
    fun deleteCloseWhileWaitingDoesNotReplyCancelledAtSession() {
        // Session-level: abandon during confirm yields CANCELLED only when both remain.
        val handle = startDelete()
        runBlocking { withTimeout(5_000) { handle.confirmation.await() } }
        assertTrue(handle.abandon())
        assertEquals(DeleteOutcome.Failed(MoveFailure.CANCELLED), awaitDelete(handle))
        // Session is free for a new delete.
        assertEquals(DeleteOutcome.Deleted, deleteAllowing())
    }

    @Test
    fun deleteConfirmationIsHandledOnce() {
        val handle = startDelete()
        runBlocking { withTimeout(5_000) { handle.confirmation.await() } }
        media.simulateSystemDeleted(photo)
        handle.allow()
        handle.deny()
        assertEquals(DeleteOutcome.Deleted, awaitDelete(handle))
    }

    @Test
    fun deleteChecksLockBeforeDialog() {
        val handle = startDelete()
        // Confirmation means requireAllowed already passed for the request.
        assertNotNull(runBlocking { withTimeout(5_000) { handle.confirmation.await() } })
        assertTrue(media.writes.contains("deleteRequest"))
        handle.deny()
        awaitDelete(handle)
    }

    @Test
    fun deleteOnAndroid10ChecksLockBeforeDelete() {
        setUp(29)
        File(dir, "lock").delete()
        val handle = startDelete()
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(handle))
        assertFalse(media.writes.contains("delete"))
    }

    @Test
    fun deleteLockedOldFileIsRefusedWithoutWriteOn29And30() {
        for (sdk in listOf(29, 30)) {
            setUp(sdk)
            val path = media.pathOf(old)
            val handle = startDelete(old)
            assertNull(runBlocking { withTimeout(5_000) { handle.confirmation.await() } })
            assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(handle))
            assertFalse(media.writes.contains("deleteRequest"))
            assertFalse(media.writes.contains("delete"))
            assertTrue(media.logs.any { "LOCK_OLD_ID" in it || "rule=OLD_ID" in it })
            assertTrue(old in media.rows)
            assertTrue(path in media.files)
        }
    }

    @Test
    fun deleteOnAndroid10SystemErrorButGoneIsSuccess() {
        setUp(29)
        media.deleteFailMode = FakeMedia.DeleteFailMode.REMOVE_ALL
        val path = media.pathOf(photo)
        assertEquals(DeleteOutcome.Deleted, awaitDelete(startDelete()))
        assertNull(media.rows[photo])
        assertNull(media.files[path])
        assertTrue(media.logs.any { "delete row failed" in it })
        assertEquals(1, media.writes.count { it == "delete" })
    }

    @Test
    fun deleteOnAndroid10SystemErrorButRemainsIsUnknownNotCancelled() {
        setUp(29)
        media.deleteFailMode = FakeMedia.DeleteFailMode.LEAVE_ALL
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(startDelete()))
        assertTrue(photo in media.rows)
        assertTrue(media.pathOf(photo) in media.files)
        assertFalse(media.logs.any { "result=CANCELLED" in it })
        assertTrue(media.logs.any { "result=UNKNOWN" in it })
        assertEquals(1, media.writes.count { it == "delete" })
    }

    @Test
    fun deleteOnAndroid10SystemErrorRowGoneFileRemainsRescansAndFails() {
        setUp(29)
        media.deleteFailMode = FakeMedia.DeleteFailMode.LEAVE_FILE
        val path = media.pathOf(photo)
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(startDelete()))
        assertTrue(media.writes.any { it.startsWith("rescan:") })
        assertTrue(path in media.files)
        assertEquals(1, media.writes.count { it == "delete" })
    }

    @Test
    fun deleteOnAndroid10WithoutLegacyStorageIsRefusedWithoutWrite() {
        setUp(29)
        media.legacy = false
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(startDelete()))
        assertTrue(media.logs.any { "NO_LEGACY_STORAGE" in it })
        assertTrue(media.writes.isEmpty())
        assertTrue(photo in media.rows)
    }

    @Test
    fun deleteRemainsQueryFailureIsUnknown() {
        setUp(29)
        media.volumesFail = true
        assertEquals(DeleteOutcome.Failed(MoveFailure.UNKNOWN), awaitDelete(startDelete()))
        assertTrue(media.logs.any { "delete remains failed" in it })
        assertTrue(media.logs.any { "result=UNKNOWN" in it })
    }
}
