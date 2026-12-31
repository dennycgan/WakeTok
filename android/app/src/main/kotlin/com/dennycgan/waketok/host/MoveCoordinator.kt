package com.dennycgan.waketok.host

import android.app.Activity
import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AndroidMoveOutcome
import com.dennycgan.waketok.generated.AndroidMoveResultDto
import com.dennycgan.waketok.generated.AndroidMoveTargetsDto
import com.dennycgan.waketok.library.FolderScanItem
import com.dennycgan.waketok.library.LibraryUnauthorizedException
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.mutation.MoveCatalog
import com.dennycgan.waketok.mutation.MoveFailure
import com.dennycgan.waketok.mutation.MoveFolder
import com.dennycgan.waketok.mutation.MoveHandle
import com.dennycgan.waketok.mutation.MoveOutcome
import com.dennycgan.waketok.mutation.MoveSource
import com.dennycgan.waketok.mutation.MoveStop
import com.dennycgan.waketok.mutation.MutationSession
import com.dennycgan.waketok.mutation.WriteConfirmation
import com.dennycgan.waketok.permission.LibraryAccess
import com.dennycgan.waketok.permission.PermissionController
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch

/** What one screen provides for moves. */
internal interface MoveScreen {
    fun hasFullAccess(): Boolean

    /** Asks once. [done] is called on the host thread. */
    fun requestWriteAccess(done: (Boolean) -> Unit)

    fun showConfirmation(request: WriteConfirmation, requestCode: Int)
}

/** Background-safe inputs. Implementations hold the application context only. */
internal interface MoveInputs : MoveCatalog {
    fun hasFullAccess(): Boolean

    fun mayWrite(): Boolean
}

/** The part of moving that belongs to one screen. All calls run on the host thread. */
internal class MoveCoordinator(
    private val session: MutationSession,
    private val screen: MoveScreen,
    private val inputs: MoveInputs,
    private val scope: CoroutineScope,
) {
    private class Active(var reply: ((Result<AndroidMoveResultDto>) -> Unit)?) {
        var handle: MoveHandle? = null
        var waitingForDialog = false

        fun replyOnce(result: Result<AndroidMoveResultDto>) {
            val callback = reply ?: return
            reply = null
            callback(result)
        }
    }

    private var active: Active? = null
    private var closed = false
    private var prepared = false

    /** Finishes an interrupted move and sets the lock, in the background. */
    fun prepare() {
        if (closed) return
        prepared = screen.hasFullAccess()
        val inputs = inputs
        session.prepare { inputs.hasFullAccess() }
    }

    /** Also covers access that was granted outside the app. */
    fun onResume(returnedFromSettings: Boolean) {
        if (returnedFromSettings || (!prepared && screen.hasFullAccess())) prepare()
    }

    suspend fun listTargets(assetIdentifier: String): AndroidMoveTargetsDto {
        if (!inputs.hasFullAccess()) throw LibraryUnauthorizedException()
        try {
            val targets = session.listTargets(MediaId.parse(assetIdentifier), inputs)
            return AndroidMoveTargetsDto(
                currentFolderIdentifier = targets.current?.encode(),
                folderIdentifiers = targets.targets.map { it.encode() },
            )
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (stop: MoveStop) {
            throw moveError(stop.failure)
        } catch (error: Exception) {
            throw mapLibraryFailure(error)
        }
    }

    fun move(assetIdentifier: String, folderIdentifier: String, reply: (Result<AndroidMoveResultDto>) -> Unit) {
        val request = Active(reply)
        if (closed) return request.replyOnce(failure(MoveFailure.CANCELLED))
        if (!screen.hasFullAccess()) return request.replyOnce(failure(MoveFailure.UNAUTHORIZED))
        if (active != null) return request.replyOnce(failure(MoveFailure.UNKNOWN))
        active = request
        val id = MediaId.parse(assetIdentifier)
        val folder = FolderId.parse(folderIdentifier)
        // Always call: on Android 10 this also tops up ACCESS_MEDIA_LOCATION when write
        // is already granted. Missing location must not block the move (callback uses write).
        screen.requestWriteAccess { granted ->
            if (active !== request) return@requestWriteAccess
            if (granted && screen.hasFullAccess()) {
                start(request, id, folder)
            } else {
                finish(request, failure(MoveFailure.UNAUTHORIZED))
            }
        }
    }

    private fun start(request: Active, id: MediaId?, folder: FolderId?) {
        val inputs = inputs
        val handle = session.startMove(id, folder, inputs) { inputs.mayWrite() }
        request.handle = handle
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            val confirmation = handle.confirmation.await()
            if (confirmation != null && active === request) {
                request.waitingForDialog = true
                try {
                    screen.showConfirmation(confirmation, CONFIRM_REQUEST_CODE)
                } catch (_: Exception) {
                    request.waitingForDialog = false
                    handle.abandon()
                    handle.result.await()
                    finish(request, failure(MoveFailure.UNKNOWN))
                    return@launch
                }
            }
            val result =
                when (val outcome = handle.result.await()) {
                    is MoveOutcome.Moved ->
                        Result.success(
                            AndroidMoveResultDto(
                                outcome = AndroidMoveOutcome.MOVED,
                                assetIdentifier = outcome.id.encode(),
                                newDisplayName = outcome.newDisplayName,
                            ),
                        )
                    is MoveOutcome.Failed -> failure(outcome.failure)
                }
            finish(request, result)
        }
    }

    private fun finish(request: Active, result: Result<AndroidMoveResultDto>) {
        if (active === request) active = null
        request.replyOnce(result)
    }

    /** False for codes of others. A result that nobody waits for is ignored. */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != CONFIRM_REQUEST_CODE) return false
        val request = active ?: return true
        if (!request.waitingForDialog) return true
        request.waitingForDialog = false
        if (resultCode == Activity.RESULT_OK) request.handle?.allow() else request.handle?.deny()
        return true
    }

    /** Before the point of no return this cancels. After it the move goes on without a reply. */
    fun close() {
        closed = true
        val request = active ?: return
        active = null
        request.waitingForDialog = false
        val handle = request.handle
        if (handle == null || (!handle.result.isCompleted && handle.abandon())) {
            request.replyOnce(failure(MoveFailure.CANCELLED))
        } else {
            request.reply = null
        }
    }

    companion object {
        const val CONFIRM_REQUEST_CODE = 4204

        private fun failure(failure: MoveFailure): Result<AndroidMoveResultDto> = Result.failure(moveError(failure))

        private fun moveError(failure: MoveFailure) =
            when (failure) {
                MoveFailure.UNAUTHORIZED ->
                    flutterError(WireNames.UNAUTHORIZED, "Photo library access is not granted")
                MoveFailure.ASSET_UNAVAILABLE -> flutterError(WireNames.ASSET_UNAVAILABLE, "Asset not found")
                MoveFailure.ALBUM_UNAVAILABLE -> flutterError(WireNames.ALBUM_UNAVAILABLE, "Folder not found")
                MoveFailure.ALBUM_NOT_WRITABLE ->
                    flutterError(WireNames.ALBUM_NOT_WRITABLE, "The asset cannot be moved to this folder")
                MoveFailure.CANCELLED -> flutterError(WireNames.OPERATION_CANCELLED, "Move cancelled")
                MoveFailure.UNKNOWN -> flutterError(WireNames.UNKNOWN, "Move failed")
            }

        fun create(
            activity: Activity,
            permission: PermissionController,
            library: MediaLibrary,
            scope: CoroutineScope,
        ): MoveCoordinator {
            val app = activity.applicationContext
            val screen =
                object : MoveScreen {
                    override fun hasFullAccess() = permission.currentAccess() == LibraryAccess.AUTHORIZED

                    override fun requestWriteAccess(done: (Boolean) -> Unit) = permission.requestWriteForMove(done)

                    override fun showConfirmation(request: WriteConfirmation, requestCode: Int) {
                        val intent = checkNotNull(request.intent) { "No confirmation" }
                        activity.startIntentSenderForResult(intent.intentSender, requestCode, null, 0, 0, 0)
                    }
                }
            val inputs =
                object : MoveInputs {
                    override fun hasFullAccess() = PermissionController.hasFullAccess(app)

                    override fun mayWrite() = hasFullAccess() && PermissionController.hasWriteForMove(app)

                    override fun source(id: MediaId): MoveSource? = library.folderItem(id)?.let(::toMoveSource)

                    override fun folders(): List<MoveFolder> = toMoveFolders(library.folderItems())
                }
            return MoveCoordinator(MutationSession.shared(app), screen, inputs, scope)
        }

        fun toMoveSource(item: FolderScanItem) =
            MoveSource(
                id = item.id,
                isVideo = item.isVideo,
                folder = item.bucketId?.let { FolderId(item.id.volumeName, it) },
                relativePath = item.relativePath,
            )

        /** The first item of a folder gives its path, as in the folder list. */
        fun toMoveFolders(items: List<FolderScanItem>): List<MoveFolder> {
            val folders = LinkedHashMap<FolderId, MoveFolder>()
            for (item in items) {
                val id = FolderId(item.id.volumeName, item.bucketId ?: continue)
                if (id !in folders) folders[id] = MoveFolder(id, item.relativePath, item.id)
            }
            return folders.values.toList()
        }
    }
}
