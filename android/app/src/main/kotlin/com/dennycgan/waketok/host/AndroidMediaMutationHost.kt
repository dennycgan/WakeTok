package com.dennycgan.waketok.host

import android.os.CancellationSignal
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AndroidFilePathDto
import com.dennycgan.waketok.generated.AndroidInterruptedMoveDto
import com.dennycgan.waketok.generated.AndroidMediaMutationApi
import com.dennycgan.waketok.generated.AndroidMoveResultDto
import com.dennycgan.waketok.generated.AndroidMoveTargetsDto
import com.dennycgan.waketok.library.LibraryUnauthorizedException
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.library.isRemovableVolume
import com.dennycgan.waketok.permission.LibraryAccess
import com.dennycgan.waketok.permission.PermissionController
import com.dennycgan.waketok.permission.PermissionStatus
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal interface MediaMutationHostBackend {
    fun currentAccess(): LibraryAccess

    /** MediaStore relative path for [id], or null when the row or path is missing. */
    fun relativePath(id: MediaId, signal: CancellationSignal?): String?
}

internal class AndroidMediaMutationHost(
    private val backend: MediaMutationHostBackend,
    scope: CoroutineScope,
    worker: CoroutineDispatcher = Dispatchers.IO,
    private val createSignal: () -> CancellationSignal? = { CancellationSignal() },
    private val moves: MoveCoordinator? = null,
) : AndroidMediaMutationApi {
    constructor(
        permission: PermissionController,
        library: MediaLibrary,
        scope: CoroutineScope,
        moves: MoveCoordinator,
    ) : this(
        backend = DefaultMediaMutationHostBackend(permission, library),
        scope = scope,
        moves = moves,
    )

    private val filePaths =
        AssetRequests<AndroidFilePathDto>(scope, worker, replaceSameAsset = false)

    private val moveTargets =
        AssetRequests<AndroidMoveTargetsDto>(scope, worker, replaceSameAsset = false)

    fun cancelAll() {
        filePaths.cancelAll()
        moveTargets.cancelAll()
        moves?.close()
    }

    override fun filePath(
        assetIdentifier: String,
        callback: (Result<AndroidFilePathDto>) -> Unit,
    ) {
        val signal = createSignal()
        val stop = {
            if (signal != null) {
                Dispatchers.IO.asExecutor().execute { signal.cancel() }
            }
        }
        filePaths.start(assetIdentifier, callback, stop) {
            requireAnyLibraryAccess()
            val id = MediaId.parse(assetIdentifier)
                ?: throw flutterError(WireNames.ASSET_UNAVAILABLE, "Invalid asset identifier")
            currentCoroutineContext().ensureActive()
            val relativePath = backend.relativePath(id, signal)
                ?: throw flutterError(WireNames.ASSET_UNAVAILABLE, "Asset not found")
            AndroidFilePathDto(
                onRemovableVolume = isRemovableVolume(id.volumeName),
                relativePath = relativePath,
            )
        }
    }

    override fun listMoveTargets(
        assetIdentifier: String,
        callback: (Result<AndroidMoveTargetsDto>) -> Unit,
    ) {
        if (moves == null) return failUnavailable("listMoveTargets", callback)
        moveTargets.start(assetIdentifier, callback, {}) { moves.listTargets(assetIdentifier) }
    }

    override fun moveAsset(
        assetIdentifier: String,
        folderIdentifier: String,
        callback: (Result<AndroidMoveResultDto>) -> Unit,
    ) {
        if (moves == null) return failUnavailable("moveAsset", callback)
        moves.move(assetIdentifier, folderIdentifier, callback)
    }

    override fun cancelMove(callback: (Result<Unit>) -> Unit) {
        failUnavailable("cancelMove", callback)
    }

    override fun deleteAsset(
        assetIdentifier: String,
        callback: (Result<Unit>) -> Unit,
    ) {
        if (moves == null) return failUnavailable("deleteAsset", callback)
        moves.deleteAsset(assetIdentifier, callback)
    }

    override fun takeInterruptedMove(
        callback: (Result<AndroidInterruptedMoveDto?>) -> Unit,
    ) {
        failUnavailable("takeInterruptedMove", callback)
    }

    private fun requireAnyLibraryAccess() {
        if (!PermissionStatus.hasLibraryAccess(backend.currentAccess())) {
            throw LibraryUnauthorizedException()
        }
    }

    private fun <T> failUnavailable(methodName: String, callback: (Result<T>) -> Unit) {
        callback(Result.failure(unavailableYet(methodName)))
    }
}

private class DefaultMediaMutationHostBackend(
    private val permission: PermissionController,
    private val library: MediaLibrary,
) : MediaMutationHostBackend {
    override fun currentAccess(): LibraryAccess = permission.currentAccess()

    override fun relativePath(
        id: MediaId,
        signal: CancellationSignal?,
    ): String? {
        val cancellation = signal ?: CancellationSignal()
        return library.details(id, cancellation)?.relativePath
    }
}
