package com.dennycgan.waketok.host

import android.os.CancellationSignal
import android.os.OperationCanceledException
import android.util.Log
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AndroidCoverDto
import com.dennycgan.waketok.generated.AndroidFolderApi
import com.dennycgan.waketok.generated.AndroidFolderCatalogDto
import com.dennycgan.waketok.generated.AndroidFolderDto
import com.dennycgan.waketok.generated.AndroidVideoMatchDto
import com.dennycgan.waketok.image.CoverLoader
import com.dennycgan.waketok.library.FolderCatalog
import com.dennycgan.waketok.library.FolderCover
import com.dennycgan.waketok.library.FolderEntry
import com.dennycgan.waketok.library.LibraryUnauthorizedException
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.library.VideoMatchRule
import com.dennycgan.waketok.permission.LibraryAccess
import com.dennycgan.waketok.permission.PermissionController
import com.dennycgan.waketok.permission.PermissionStatus
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal interface FolderHostBackend {
    fun currentAccess(): LibraryAccess
    fun listFolders(videoMatch: VideoMatchRule?, limited: Boolean): FolderCatalog
    fun resolveFolders(folderIdentifiers: List<String>, videoMatch: VideoMatchRule?): List<String>
    fun libraryState(): String
    suspend fun loadCover(
        assetIdentifier: String,
        targetSizePx: Long,
        signal: CancellationSignal?,
    ): ByteArray?
}

internal class AndroidFolderHost(
    private val backend: FolderHostBackend,
    private val scope: CoroutineScope,
    private val worker: CoroutineDispatcher = Dispatchers.IO,
    private val createSignal: () -> CancellationSignal? = { CancellationSignal() },
    private val coverLog: (hit: Boolean, elapsedMs: Long) -> Unit = ::logCover,
) : AndroidFolderApi {
    constructor(
        permission: PermissionController,
        library: MediaLibrary,
        covers: CoverLoader,
        scope: CoroutineScope,
    ) : this(
        backend = DefaultFolderHostBackend(permission, library, covers),
        scope = scope,
    )

    private class PendingRequest<T>(
        private val callback: (Result<T>) -> Unit,
        val stop: () -> Unit,
    ) {
        private val replied = AtomicBoolean(false)
        var job: Job? = null

        fun replyOnce(result: Result<T>) {
            if (replied.compareAndSet(false, true)) {
                callback(result)
            }
        }

        fun cancel() {
            job?.cancel()
            stop()
            replyOnce(
                Result.failure(
                    flutterError(WireNames.OPERATION_CANCELLED, "Folder request cancelled"),
                ),
            )
        }
    }

    private val pending = LinkedHashSet<PendingRequest<*>>()

    fun cancelAll() {
        val active = pending.toList()
        pending.clear()
        for (request in active) {
            request.cancel()
        }
    }

    override fun listFolders(
        videoMatch: AndroidVideoMatchDto?,
        callback: (Result<AndroidFolderCatalogDto>) -> Unit,
    ) {
        runTask(callback) {
            val access = requireAnyLibraryAccess()
            val rule = videoMatch?.toRule()
            backend.listFolders(rule, limited = access == LibraryAccess.LIMITED).toDto()
        }
    }

    override fun resolveFolders(
        folderIdentifiers: List<String>,
        videoMatch: AndroidVideoMatchDto?,
        callback: (Result<List<String>>) -> Unit,
    ) {
        runTask(callback) {
            requireFullLibraryAccess()
            backend.resolveFolders(folderIdentifiers, videoMatch?.toRule())
        }
    }

    override fun requestCover(
        assetIdentifier: String,
        targetSizePx: Long,
        callback: (Result<ByteArray?>) -> Unit,
    ) {
        val signal = createSignal()
        val stop = {
            if (signal != null) {
                worker.asExecutor().execute { signal.cancel() }
            }
        }
        runTask(callback, stop = stop) {
            requireAnyLibraryAccess()
            val startNs = System.nanoTime()
            val bytes = backend.loadCover(assetIdentifier, targetSizePx, signal)
            val elapsedMs = (System.nanoTime() - startNs) / 1_000_000L
            coverLog(bytes != null, elapsedMs)
            bytes
        }
    }

    override fun libraryState(callback: (Result<String>) -> Unit) {
        runTask(callback) {
            requireAnyLibraryAccess()
            backend.libraryState()
        }
    }

    private fun <T> runTask(
        callback: (Result<T>) -> Unit,
        stop: () -> Unit = {},
        block: suspend () -> T,
    ) {
        val request = PendingRequest(callback, stop)
        pending.add(request)
        request.job =
            scope.launch(start = CoroutineStart.UNDISPATCHED) {
                val result: Result<T> =
                    try {
                        Result.success(
                            withContext(worker) {
                                currentCoroutineContext().ensureActive()
                                block()
                            },
                        )
                    } catch (cancelled: CancellationException) {
                        Result.failure(
                            flutterError(WireNames.OPERATION_CANCELLED, "Folder request cancelled"),
                        )
                    } catch (_: OperationCanceledException) {
                        Result.failure(
                            flutterError(WireNames.OPERATION_CANCELLED, "Folder request cancelled"),
                        )
                    } catch (error: Throwable) {
                        Result.failure(mapFolderFailure(error))
                    }
                pending.remove(request)
                request.replyOnce(result)
            }
    }

    private fun requireAnyLibraryAccess(): LibraryAccess {
        val access = backend.currentAccess()
        if (!PermissionStatus.hasLibraryAccess(access)) {
            throw LibraryUnauthorizedException()
        }
        return access
    }

    private fun requireFullLibraryAccess() {
        if (backend.currentAccess() != LibraryAccess.AUTHORIZED) {
            throw LibraryUnauthorizedException()
        }
    }

    private fun mapFolderFailure(error: Throwable): Throwable {
        if (error is SecurityException) {
            return mapLibraryFailure(LibraryUnauthorizedException())
        }
        return mapLibraryFailure(error)
    }

    private fun AndroidVideoMatchDto.toRule(): VideoMatchRule {
        return VideoMatchRule(
            relativePath = relativePath,
            fileNamePattern = fileNamePattern,
        )
    }

    private fun FolderCatalog.toDto(): AndroidFolderCatalogDto {
        return AndroidFolderCatalogDto(
            libraryState = libraryState,
            photoCount = photoCount,
            videoCount = videoCount,
            volumeNames = volumeNames,
            folders = folders.map { it.toDto() },
            newestVideo = newestVideo?.toDto(),
            matchedVideoCount = matchedVideoCount,
            newestMatchedVideo = newestMatchedVideo?.toDto(),
        )
    }

    private fun FolderEntry.toDto(): AndroidFolderDto {
        return AndroidFolderDto(
            folderIdentifier = id.encode(),
            volumeName = id.volumeName,
            onRemovableVolume = onRemovableVolume,
            displayName = displayName,
            relativePath = relativePath,
            itemCount = itemCount,
            cover = cover.toDto(),
        )
    }

    private fun FolderCover.toDto(): AndroidCoverDto {
        return AndroidCoverDto(
            assetIdentifier = assetId.encode(),
            rank = rank,
        )
    }

    private class DefaultFolderHostBackend(
        private val permission: PermissionController,
        private val library: MediaLibrary,
        private val covers: CoverLoader,
    ) : FolderHostBackend {
        override fun currentAccess(): LibraryAccess = permission.currentAccess()

        override fun listFolders(videoMatch: VideoMatchRule?, limited: Boolean): FolderCatalog {
            return library.listFolders(videoMatch, limited)
        }

        override fun resolveFolders(
            folderIdentifiers: List<String>,
            videoMatch: VideoMatchRule?,
        ): List<String> {
            return library.resolveFolders(folderIdentifiers, videoMatch)
        }

        override fun libraryState(): String = library.libraryState()

        override suspend fun loadCover(
            assetIdentifier: String,
            targetSizePx: Long,
            signal: CancellationSignal?,
        ): ByteArray? {
            val mediaId = MediaId.parse(assetIdentifier) ?: return null
            val uri = library.mediaUri(mediaId, signal) ?: return null
            return covers.load(uri, targetSizePx, signal)
        }
    }

    private companion object {
        const val LOG_TAG = "WakeTokLibrary"

        fun logCover(hit: Boolean, elapsedMs: Long) {
            Log.i(LOG_TAG, "requestCover hit=$hit ms=$elapsedMs")
        }
    }
}
