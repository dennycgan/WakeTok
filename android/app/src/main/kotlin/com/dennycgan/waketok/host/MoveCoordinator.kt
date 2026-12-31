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
import com.dennycgan.waketok.mutation.DeleteHandle
import com.dennycgan.waketok.mutation.DeleteOutcome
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
import com.dennycgan.waketok.permission.PermissionStatus
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch

/** What one screen provides for moves and permanent deletes. */
internal interface MoveScreen {
    fun hasFullAccess(): Boolean

    fun hasLibraryAccess(): Boolean

    /** Asks once. [done] is called on the host thread. */
    fun requestWriteAccess(done: (Boolean) -> Unit)

    fun showConfirmation(request: WriteConfirmation, requestCode: Int)
}

/** Background-safe inputs. Implementations hold the application context only. */
internal interface MoveInputs : MoveCatalog {
    fun hasFullAccess(): Boolean

    fun hasLibraryAccess(): Boolean

    fun mayWrite(): Boolean

    /** Full or limited access, plus Android 10 write when needed. */
    fun mayDelete(): Boolean
}

/** The part of moving and deleting that belongs to one screen. Host thread only. */
internal class MoveCoordinator(
    private val session: MutationSession,
    private val screen: MoveScreen,
    private val inputs: MoveInputs,
    private val scope: CoroutineScope,
) {
    private class ActiveMove(var reply: ((Result<AndroidMoveResultDto>) -> Unit)?) {
        var handle: MoveHandle? = null
        var waitingForDialog = false

        fun replyOnce(result: Result<AndroidMoveResultDto>) {
            val callback = reply ?: return
            reply = null
            callback(result)
        }
    }

    private class ActiveDelete(var reply: ((Result<Unit>) -> Unit)?) {
        var handle: DeleteHandle? = null
        var waitingForDialog = false

        fun replyOnce(result: Result<Unit>) {
            val callback = reply ?: return
            reply = null
            callback(result)
        }
    }

    private var activeMove: ActiveMove? = null
    private var activeDelete: ActiveDelete? = null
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
        val request = ActiveMove(reply)
        if (closed) return request.replyOnce(moveFailure(MoveFailure.CANCELLED))
        if (!screen.hasFullAccess()) return request.replyOnce(moveFailure(MoveFailure.UNAUTHORIZED))
        if (activeMove != null || activeDelete != null) {
            return request.replyOnce(moveFailure(MoveFailure.UNKNOWN))
        }
        activeMove = request
        val id = MediaId.parse(assetIdentifier)
        val folder = FolderId.parse(folderIdentifier)
        // Always call: on Android 10 this also tops up ACCESS_MEDIA_LOCATION when write
        // is already granted. Missing location must not block the move (callback uses write).
        screen.requestWriteAccess { granted ->
            if (activeMove !== request) return@requestWriteAccess
            if (granted && screen.hasFullAccess()) {
                startMove(request, id, folder)
            } else {
                finishMove(request, moveFailure(MoveFailure.UNAUTHORIZED))
            }
        }
    }

    fun deleteAsset(assetIdentifier: String, reply: (Result<Unit>) -> Unit) {
        val request = ActiveDelete(reply)
        if (closed) return request.replyOnce(deleteFailure(MoveFailure.CANCELLED))
        if (!screen.hasLibraryAccess()) return request.replyOnce(deleteFailure(MoveFailure.UNAUTHORIZED))
        if (activeMove != null || activeDelete != null) {
            return request.replyOnce(deleteFailure(MoveFailure.UNKNOWN))
        }
        activeDelete = request
        val id = MediaId.parse(assetIdentifier)
        screen.requestWriteAccess { granted ->
            if (activeDelete !== request) return@requestWriteAccess
            if (granted && screen.hasLibraryAccess()) {
                startDelete(request, id)
            } else {
                finishDelete(request, deleteFailure(MoveFailure.UNAUTHORIZED))
            }
        }
    }

    private fun startMove(request: ActiveMove, id: MediaId?, folder: FolderId?) {
        val inputs = inputs
        val handle = session.startMove(id, folder, inputs) { inputs.mayWrite() }
        request.handle = handle
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            val confirmation = handle.confirmation.await()
            if (confirmation != null && activeMove === request) {
                request.waitingForDialog = true
                try {
                    screen.showConfirmation(confirmation, CONFIRM_REQUEST_CODE)
                } catch (_: Exception) {
                    request.waitingForDialog = false
                    handle.abandon()
                    handle.result.await()
                    finishMove(request, moveFailure(MoveFailure.UNKNOWN))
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
                    is MoveOutcome.Failed -> moveFailure(outcome.failure)
                }
            finishMove(request, result)
        }
    }

    private fun startDelete(request: ActiveDelete, id: MediaId?) {
        val inputs = inputs
        val handle = session.startDelete(id) { inputs.mayDelete() }
        request.handle = handle
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            val confirmation = handle.confirmation.await()
            if (confirmation != null && activeDelete === request) {
                request.waitingForDialog = true
                try {
                    screen.showConfirmation(confirmation, DELETE_CONFIRM_REQUEST_CODE)
                } catch (_: Exception) {
                    request.waitingForDialog = false
                    handle.abandon()
                    handle.result.await()
                    finishDelete(request, deleteFailure(MoveFailure.UNKNOWN))
                    return@launch
                }
            }
            val result =
                when (val outcome = handle.result.await()) {
                    is DeleteOutcome.Deleted -> Result.success(Unit)
                    is DeleteOutcome.Failed -> deleteFailure(outcome.failure)
                }
            finishDelete(request, result)
        }
    }

    private fun finishMove(request: ActiveMove, result: Result<AndroidMoveResultDto>) {
        if (activeMove === request) activeMove = null
        request.replyOnce(result)
    }

    private fun finishDelete(request: ActiveDelete, result: Result<Unit>) {
        if (activeDelete === request) activeDelete = null
        request.replyOnce(result)
    }

    /** False for codes of others. A result that nobody waits for is ignored. */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        when (requestCode) {
            CONFIRM_REQUEST_CODE -> {
                val request = activeMove ?: return true
                if (!request.waitingForDialog) return true
                request.waitingForDialog = false
                if (resultCode == Activity.RESULT_OK) request.handle?.allow() else request.handle?.deny()
                return true
            }
            DELETE_CONFIRM_REQUEST_CODE -> {
                val request = activeDelete ?: return true
                if (!request.waitingForDialog) return true
                request.waitingForDialog = false
                if (resultCode == Activity.RESULT_OK) request.handle?.allow() else request.handle?.deny()
                return true
            }
            else -> return false
        }
    }

    /**
     * Before the point of no return this cancels. After it the work goes on
     * without a reply. A delete dialog that is already up must not reply
     * cancelled — the system may still Allow and delete the file.
     */
    fun close() {
        closed = true
        activeMove?.let { request ->
            activeMove = null
            request.waitingForDialog = false
            val handle = request.handle
            if (handle == null || (!handle.result.isCompleted && handle.abandon())) {
                request.replyOnce(moveFailure(MoveFailure.CANCELLED))
            } else {
                request.reply = null
            }
        }
        activeDelete?.let { request ->
            val waiting = request.waitingForDialog
            activeDelete = null
            request.waitingForDialog = false
            val handle = request.handle
            if (waiting) {
                // Dialog already shown: do not reply cancelled; free the session.
                request.reply = null
                handle?.abandon()
            } else if (handle == null || (!handle.result.isCompleted && handle.abandon())) {
                request.replyOnce(deleteFailure(MoveFailure.CANCELLED))
            } else {
                request.reply = null
            }
        }
    }

    companion object {
        const val CONFIRM_REQUEST_CODE = 4204
        const val DELETE_CONFIRM_REQUEST_CODE = 4205

        private fun moveFailure(failure: MoveFailure): Result<AndroidMoveResultDto> =
            Result.failure(moveError(failure))

        private fun deleteFailure(failure: MoveFailure): Result<Unit> =
            Result.failure(deleteError(failure))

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

        private fun deleteError(failure: MoveFailure) =
            when (failure) {
                MoveFailure.UNAUTHORIZED ->
                    flutterError(WireNames.UNAUTHORIZED, "Photo library access is not granted")
                MoveFailure.ASSET_UNAVAILABLE -> flutterError(WireNames.ASSET_UNAVAILABLE, "Asset not found")
                MoveFailure.CANCELLED -> flutterError(WireNames.OPERATION_CANCELLED, "Delete cancelled")
                MoveFailure.ALBUM_UNAVAILABLE,
                MoveFailure.ALBUM_NOT_WRITABLE,
                MoveFailure.UNKNOWN,
                -> flutterError(WireNames.UNKNOWN, "Delete failed")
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

                    override fun hasLibraryAccess() =
                        PermissionStatus.hasLibraryAccess(permission.currentAccess())

                    override fun requestWriteAccess(done: (Boolean) -> Unit) = permission.requestWriteForMove(done)

                    override fun showConfirmation(request: WriteConfirmation, requestCode: Int) {
                        val intent = checkNotNull(request.intent) { "No confirmation" }
                        activity.startIntentSenderForResult(intent.intentSender, requestCode, null, 0, 0, 0)
                    }
                }
            val inputs =
                object : MoveInputs {
                    override fun hasFullAccess() = PermissionController.hasFullAccess(app)

                    override fun hasLibraryAccess() =
                        PermissionStatus.hasLibraryAccess(
                            PermissionStatus.resolve(
                                PermissionStatus.snapshot(
                                    sdkInt = android.os.Build.VERSION.SDK_INT,
                                    isGranted = {
                                        app.checkSelfPermission(it) ==
                                            android.content.pm.PackageManager.PERMISSION_GRANTED
                                    },
                                    shouldShowRationale = { false },
                                    requestCompletedWithoutGrant = false,
                                ),
                            ),
                        )

                    override fun mayWrite() = hasFullAccess() && PermissionController.hasWriteForMove(app)

                    override fun mayDelete() = hasLibraryAccess() && PermissionController.hasWriteForMove(app)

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
