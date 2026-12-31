package com.dennycgan.waketok.host

import android.app.Activity
import android.os.CancellationSignal
import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AndroidMoveOutcome
import com.dennycgan.waketok.generated.AndroidMoveResultDto
import com.dennycgan.waketok.generated.AndroidMoveTargetsDto
import com.dennycgan.waketok.generated.FlutterError
import com.dennycgan.waketok.library.FolderScanItem
import com.dennycgan.waketok.mutation.FakeMedia
import com.dennycgan.waketok.mutation.MoveCatalog
import com.dennycgan.waketok.mutation.MutationSession
import com.dennycgan.waketok.mutation.OperationJournal
import com.dennycgan.waketok.mutation.PrivateRecords
import com.dennycgan.waketok.mutation.TestQueue
import com.dennycgan.waketok.mutation.WriteConfirmation
import com.dennycgan.waketok.permission.LibraryAccess
import com.dennycgan.waketok.permission.PermissionController
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class MoveCoordinatorTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val queue = TestQueue()
    private val code = MoveCoordinator.CONFIRM_REQUEST_CODE
    private val deleteCode = MoveCoordinator.DELETE_CONFIRM_REQUEST_CODE
    private lateinit var media: FakeMedia
    private lateinit var session: MutationSession
    private lateinit var trips: FolderId
    private lateinit var photo: MediaId
    private var access = true
    private var write = true
    private val dir get() = File(temp.root, "mutation")
    private val journal get() = OperationJournal(PrivateRecords(dir))
    private val movedPath = "/storage/emulated/0/Pictures/Trips/a20.jpg"

    private inner class Screen : MoveScreen {
        var asked = 0
        var shown = 0
        var showFails = false
        var pending: ((Boolean) -> Unit)? = null
        override fun hasFullAccess() = access
        override fun hasLibraryAccess() = access
        override fun requestWriteAccess(done: (Boolean) -> Unit) {
            asked++
            // Match PermissionController: nothing missing → callback at once.
            if (write) {
                done(true)
            } else {
                pending = done
            }
        }
        var lastRequestCode = 0
        override fun showConfirmation(request: WriteConfirmation, requestCode: Int) {
            lastRequestCode = requestCode
            assertTrue(requestCode == code || requestCode == deleteCode)
            if (showFails) throw IllegalStateException()
            shown++
        }
        fun answer(granted: Boolean) {
            write = granted
            pending!!.invoke(granted)
        }
    }

    private inner class Ui {
        val screen = Screen()
        val scope = CoroutineScope(SupervisorJob() + queue)
        val replies = mutableListOf<Result<AndroidMoveResultDto>>()
        val deleteReplies = mutableListOf<Result<Unit>>()
        val moves =
            MoveCoordinator(
                session,
                screen,
                object : MoveInputs, MoveCatalog by media {
                    override fun hasFullAccess() = access
                    override fun hasLibraryAccess() = access
                    override fun mayWrite() = access && write
                    override fun mayDelete() = access && write
                },
                scope,
            )
        val host =
            AndroidMediaMutationHost(
                backend = object : MediaMutationHostBackend {
                    override fun currentAccess() = LibraryAccess.AUTHORIZED
                    override fun relativePath(id: MediaId, signal: CancellationSignal?): String? = null
                },
                scope = scope,
                worker = queue,
                createSignal = { null },
                moves = moves,
            )

        fun move(folder: String = trips.encode()) {
            host.moveAsset(photo.encode(), folder) { replies += it }
            queue.drain()
        }

        fun delete(id: MediaId = photo) {
            host.deleteAsset(id.encode()) { deleteReplies += it }
            queue.drain()
        }

        fun targets(): Result<AndroidMoveTargetsDto> {
            var result: Result<AndroidMoveTargetsDto>? = null
            host.listMoveTargets(photo.encode()) { result = it }
            queue.drain()
            return result!!
        }

        fun close() {
            host.cancelAll()
            scope.cancel()
        }

        fun error() = (replies.single().exceptionOrNull() as FlutterError).code

        fun deleteError() = (deleteReplies.single().exceptionOrNull() as FlutterError).code
    }

    private fun setUp(sdk: Int = 30): Ui {
        media = FakeMedia(sdk)
        media.folder(1, "DCIM/Camera/")
        trips = media.folder(2, "Pictures/Trips/")
        session = media.session(dir, queue)
        val ui = Ui()
        ui.moves.prepare()
        queue.drain()
        media.now = 2_000
        photo = media.add(20, "DCIM/Camera/")
        return ui
    }

    @Test
    fun listsTargetsThroughTheHost() {
        val ui = setUp()
        assertEquals(AndroidMoveTargetsDto("external_primary:1", listOf(trips.encode())), ui.targets().getOrThrow())
        access = false
        assertEquals(WireNames.UNAUTHORIZED, (ui.targets().exceptionOrNull() as FlutterError).code)
        access = true
        media.rows.clear()
        assertEquals(WireNames.ASSET_UNAVAILABLE, (ui.targets().exceptionOrNull() as FlutterError).code)
    }

    @Test
    fun allowRepliesOnce() {
        val ui = setUp()
        ui.move()
        assertEquals(1, ui.screen.shown)
        assertTrue(ui.moves.onActivityResult(code, Activity.RESULT_OK))
        assertTrue(ui.moves.onActivityResult(code, Activity.RESULT_CANCELED))
        queue.drain()
        assertTrue(ui.moves.onActivityResult(code, Activity.RESULT_OK))
        queue.drain()
        assertEquals(AndroidMoveResultDto(AndroidMoveOutcome.MOVED, photo.encode(), null), ui.replies.single().getOrThrow())
    }

    @Test
    fun denyIsCancelled() {
        val ui = setUp()
        ui.move()
        ui.moves.onActivityResult(code, Activity.RESULT_CANCELED)
        queue.drain()
        assertEquals(WireNames.OPERATION_CANCELLED, ui.error())
    }

    @Test
    fun otherCodesAreNotHandled() {
        val ui = setUp()
        assertNotEquals(PermissionController.REQUEST_CODE, code)
        assertNotEquals(PermissionController.WRITE_REQUEST_CODE, code)
        assertTrue(ui.moves.onActivityResult(code, Activity.RESULT_OK))
        ui.move()
        assertFalse(ui.moves.onActivityResult(PermissionController.REQUEST_CODE, Activity.RESULT_OK))
        queue.drain()
        assertTrue(ui.replies.isEmpty())
        assertEquals(listOf("request"), media.writes)
    }

    @Test
    fun errorsUseWireNames() {
        val ui = setUp()
        ui.move("external_primary:1")
        assertEquals("albumNotWritable", ui.error())
        ui.replies.clear()
        ui.move("nonsense")
        assertEquals(WireNames.ALBUM_UNAVAILABLE, ui.error())
        ui.replies.clear()
        ui.screen.showFails = true
        ui.move()
        assertEquals(WireNames.UNKNOWN, ui.error())
        assertNull(journal.read())
        ui.replies.clear()
        access = false
        ui.move()
        assertEquals(WireNames.UNAUTHORIZED, ui.error())
    }

    @Test
    fun closingWhileWaitingCancelsAndIgnoresLateAllow() {
        val ui = setUp()
        ui.move()
        ui.close()
        assertEquals(WireNames.OPERATION_CANCELLED, ui.error())
        val next = Ui()
        next.moves.prepare()
        assertTrue(next.moves.onActivityResult(code, Activity.RESULT_OK))
        ui.moves.onActivityResult(code, Activity.RESULT_OK)
        queue.drain()
        assertEquals(1, ui.replies.size)
        assertEquals(listOf("request"), media.writes)
        assertNull(journal.read())
    }

    @Test
    fun closingAfterAllowFinishesWithoutReply() {
        val ui = setUp()
        ui.move()
        ui.moves.onActivityResult(code, Activity.RESULT_OK)
        ui.close()
        val next = Ui()
        next.moves.prepare()
        next.move()
        queue.drain()
        assertEquals(movedPath, media.pathOf(photo))
        assertTrue(ui.replies.isEmpty())
        assertEquals(WireNames.UNKNOWN, next.error())
        assertFalse(media.logs.any { it.startsWith("recovery") })
    }

    @Test
    fun rebuiltScreenDuringPathMoveLeavesItAlone() {
        val ui = setUp(29)
        val next = Ui()
        media.onWrite = {
            if (it == "rename") {
                ui.close()
                next.moves.prepare()
                next.move()
                assertEquals(photo, journal.read()!!.source)
            }
        }
        ui.move()
        assertEquals(movedPath, media.pathOf(photo))
        assertTrue(ui.replies.isEmpty())
        assertEquals(WireNames.UNKNOWN, next.error())
        assertFalse(media.logs.any { it.startsWith("recovery") })
    }

    @Test
    fun missingWriteAccessIsAskedOnce() {
        val ui = setUp(29)
        write = false
        ui.move()
        assertEquals(1, ui.screen.asked)
        ui.screen.answer(false)
        queue.drain()
        assertEquals(WireNames.UNAUTHORIZED, ui.error())
        assertEquals(1, ui.screen.asked)
        assertTrue(media.writes.isEmpty())

        ui.replies.clear()
        ui.move()
        ui.screen.answer(true)
        queue.drain()
        assertEquals(2, ui.screen.asked)
        assertTrue(ui.replies.single().isSuccess)
    }

    @Test
    fun writeAlreadyGrantedStillTopsUpMovePermissions() {
        val ui = setUp(29)
        write = true
        ui.move()
        assertEquals(1, ui.screen.asked)
        ui.moves.onActivityResult(code, Activity.RESULT_OK)
        queue.drain()
        assertTrue(ui.replies.single().isSuccess)
    }

    @Test
    fun closingWhileAskingForWriteAccessCancels() {
        val ui = setUp(29)
        write = false
        ui.move()
        ui.close()
        ui.screen.answer(true)
        queue.drain()
        assertEquals(WireNames.OPERATION_CANCELLED, ui.error())
        assertTrue(media.writes.isEmpty())
    }

    @Test
    fun returningFromSettingsPrepares() {
        access = false
        val ui = setUp()
        ui.moves.onResume(false)
        queue.drain()
        assertEquals(0, media.snapshots)
        access = true
        ui.moves.onResume(true)
        queue.drain()
        assertEquals(1, media.snapshots)
        media.version = "v2"
        ui.moves.onResume(false)
        queue.drain()
        assertEquals(1, media.snapshots)
        ui.moves.onResume(true)
        queue.drain()
        assertEquals(2, media.snapshots)
    }

    @Test
    fun foldersKeepTheRawPath() {
        fun item(id: Long, bucket: Long?, path: String?) =
            FolderScanItem(MediaId("external_primary", id), false, null, bucket, "Name", path, "a.jpg")
        val folders = MoveCoordinator.toMoveFolders(listOf(item(1, 5, null), item(2, 5, "DCIM/"), item(3, null, "DCIM/")))
        assertEquals(1, folders.size)
        assertNull(folders.single().relativePath)
        assertEquals(FolderId("external_primary", 5), MoveCoordinator.toMoveSource(item(1, 5, "/")).folder)
    }

    @Test
    fun deleteAllowRepliesOnce() {
        val ui = setUp()
        ui.delete()
        assertEquals(1, ui.screen.shown)
        assertEquals(deleteCode, ui.screen.lastRequestCode)
        media.simulateSystemDeleted(photo)
        assertTrue(ui.moves.onActivityResult(deleteCode, Activity.RESULT_OK))
        assertTrue(ui.moves.onActivityResult(deleteCode, Activity.RESULT_CANCELED))
        queue.drain()
        assertTrue(ui.moves.onActivityResult(deleteCode, Activity.RESULT_OK))
        queue.drain()
        assertTrue(ui.deleteReplies.single().isSuccess)
    }

    @Test
    fun deleteDenyIsCancelled() {
        val ui = setUp()
        ui.delete()
        ui.moves.onActivityResult(deleteCode, Activity.RESULT_CANCELED)
        queue.drain()
        assertEquals(WireNames.OPERATION_CANCELLED, ui.deleteError())
        assertTrue(photo in media.rows)
    }

    @Test
    fun deleteCloseWhileDialogIsUpDoesNotReplyCancelled() {
        val ui = setUp()
        ui.delete()
        assertEquals(1, ui.screen.shown)
        ui.moves.close()
        queue.drain()
        assertTrue(ui.deleteReplies.isEmpty())
        assertFalse(session.isBusy)
        // A new coordinator on the same session can delete again.
        val ui2 = Ui()
        ui2.delete()
        media.simulateSystemDeleted(photo)
        ui2.moves.onActivityResult(deleteCode, Activity.RESULT_OK)
        queue.drain()
        assertTrue(ui2.deleteReplies.single().isSuccess)
        ui2.close()
    }

    @Test
    fun moveWhileDeleteIsBusyFails() {
        val ui = setUp()
        ui.delete()
        ui.move()
        assertEquals(WireNames.UNKNOWN, ui.error())
        media.simulateSystemDeleted(photo)
        ui.moves.onActivityResult(deleteCode, Activity.RESULT_OK)
        queue.drain()
        assertTrue(ui.deleteReplies.single().isSuccess)
    }

    @Test
    fun deleteWhileMoveIsBusyFails() {
        val ui = setUp()
        ui.move()
        ui.delete()
        assertEquals(WireNames.UNKNOWN, ui.deleteError())
        ui.moves.onActivityResult(code, Activity.RESULT_OK)
        queue.drain()
        assertTrue(ui.replies.single().isSuccess)
    }

    @Test
    fun deleteOnAndroid10NeedsNoSystemDialog() {
        val ui = setUp(29)
        ui.delete()
        assertEquals(0, ui.screen.shown)
        queue.drain()
        assertTrue(ui.deleteReplies.single().isSuccess)
        assertNull(media.rows[photo])
    }
}
