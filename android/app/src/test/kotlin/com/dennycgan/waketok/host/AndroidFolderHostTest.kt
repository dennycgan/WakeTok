package com.dennycgan.waketok.host

import android.os.CancellationSignal
import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AndroidFolderCatalogDto
import com.dennycgan.waketok.generated.AndroidVideoMatchDto
import com.dennycgan.waketok.generated.FlutterError
import com.dennycgan.waketok.library.FolderCatalog
import com.dennycgan.waketok.library.FolderCover
import com.dennycgan.waketok.library.FolderEntry
import com.dennycgan.waketok.library.LibraryQueryException
import com.dennycgan.waketok.library.VideoMatchRule
import com.dennycgan.waketok.permission.LibraryAccess
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidFolderHostTest {
    private class Queue : CoroutineDispatcher() {
        private val tasks = ArrayDeque<Runnable>()

        override fun dispatch(context: CoroutineContext, block: Runnable) {
            tasks.addLast(block)
        }

        fun drain() {
            while (tasks.isNotEmpty()) {
                tasks.removeFirst().run()
            }
        }
    }

    private class FakeBackend : FolderHostBackend {
        var access: LibraryAccess = LibraryAccess.AUTHORIZED
        var catalog: FolderCatalog =
            FolderCatalog(
                libraryState = "state-1",
                photoCount = 3L,
                videoCount = 2L,
                volumeNames = listOf("external_primary"),
                folders =
                    listOf(
                        FolderEntry(
                            id = FolderId("external_primary", 10L),
                            displayName = "Garden",
                            relativePath = "Pictures/Garden/",
                            onRemovableVolume = false,
                            itemCount = 3L,
                            cover = FolderCover(MediaId("external_primary", 7L), rank = 0L),
                        ),
                    ),
                newestVideo = FolderCover(MediaId("external_primary", 8L), rank = 1L),
                matchedVideoCount = 1L,
                newestMatchedVideo = FolderCover(MediaId("external_primary", 8L), rank = 1L),
            )
        var resolved: List<String> = listOf("external_primary:8", "external_primary:7")
        var stateToken: String = "state-1"
        var coverBytes: ByteArray? = byteArrayOf(1, 2, 3)
        var nextError: Throwable? = null
        var lastLimited: Boolean? = null
        var resolveCalls: Int = 0

        override fun currentAccess(): LibraryAccess = access

        override fun listFolders(videoMatch: VideoMatchRule?, limited: Boolean): FolderCatalog {
            lastLimited = limited
            nextError?.let { throw it }
            return if (limited) {
                catalog.copy(
                    folders = emptyList(),
                    newestVideo = null,
                    matchedVideoCount = 0L,
                    newestMatchedVideo = null,
                )
            } else {
                catalog
            }
        }

        override fun resolveFolders(
            folderIdentifiers: List<String>,
            videoMatch: VideoMatchRule?,
        ): List<String> {
            resolveCalls++
            nextError?.let { throw it }
            return resolved
        }

        override fun libraryState(): String {
            nextError?.let { throw it }
            return stateToken
        }

        override suspend fun loadCover(
            assetIdentifier: String,
            targetSizePx: Long,
            signal: CancellationSignal?,
        ): ByteArray? {
            nextError?.let { throw it }
            return coverBytes
        }
    }

    private val hostQueue = Queue()
    private val workerQueue = Queue()
    private val scope = CoroutineScope(SupervisorJob() + hostQueue)
    private val backend = FakeBackend()
    private val host =
        AndroidFolderHost(
            backend = backend,
            scope = scope,
            worker = workerQueue,
            createSignal = { null },
            coverLog = { _, _ -> },
        )

    @After
    fun tearDown() {
        scope.cancel()
        workerQueue.drain()
        hostQueue.drain()
    }

    private fun pump() {
        workerQueue.drain()
        hostQueue.drain()
    }

    @Test
    fun allFourMethodsReplyOnceWithMappedSuccessResults() {
        val catalogs = mutableListOf<Result<AndroidFolderCatalogDto>>()
        val resolved = mutableListOf<Result<List<String>>>()
        val covers = mutableListOf<Result<ByteArray?>>()
        val states = mutableListOf<Result<String>>()

        host.listFolders(AndroidVideoMatchDto("Movies/", "^clip\\.mp4$")) { catalogs += it }
        host.resolveFolders(listOf("external_primary:10"), null) { resolved += it }
        host.requestCover("external_primary:7", 256L) { covers += it }
        host.libraryState { states += it }

        // Nothing finishes on the calling thread before the worker runs.
        assertTrue(catalogs.isEmpty())
        assertTrue(resolved.isEmpty())
        assertTrue(covers.isEmpty())
        assertTrue(states.isEmpty())

        pump()

        assertEquals(1, catalogs.size)
        val dto = catalogs.single().getOrThrow()
        assertEquals("state-1", dto.libraryState)
        assertEquals(3L, dto.photoCount)
        assertEquals(2L, dto.videoCount)
        assertEquals(1, dto.folders.size)
        assertEquals("external_primary:10", dto.folders.single().folderIdentifier)
        assertEquals("external_primary", dto.folders.single().volumeName)
        assertEquals("external_primary:7", dto.folders.single().cover.assetIdentifier)
        assertEquals(false, backend.lastLimited)

        assertEquals(1, resolved.size)
        assertEquals(listOf("external_primary:8", "external_primary:7"), resolved.single().getOrThrow())

        assertEquals(1, covers.size)
        assertArrayEquals(byteArrayOf(1, 2, 3), covers.single().getOrThrow())

        assertEquals(1, states.size)
        assertEquals("state-1", states.single().getOrThrow())
    }

    @Test
    fun deniedPermissionReturnsUnauthorizedOnceForEveryMethod() {
        backend.access = LibraryAccess.DENIED
        val codes = mutableListOf<String>()

        host.listFolders(null) { codes += (it.exceptionOrNull() as FlutterError).code }
        host.resolveFolders(listOf("external_primary:10"), null) {
            codes += (it.exceptionOrNull() as FlutterError).code
        }
        host.requestCover("external_primary:7", 256L) {
            codes += (it.exceptionOrNull() as FlutterError).code
        }
        host.libraryState { codes += (it.exceptionOrNull() as FlutterError).code }
        pump()

        assertEquals(
            listOf(
                WireNames.UNAUTHORIZED,
                WireNames.UNAUTHORIZED,
                WireNames.UNAUTHORIZED,
                WireNames.UNAUTHORIZED,
            ),
            codes,
        )
        assertEquals(0, backend.resolveCalls)
    }

    @Test
    fun limitedAccessAllowsPartialCatalogCoverAndStateButRejectsResolveFolders() {
        backend.access = LibraryAccess.LIMITED
        val catalogResults = mutableListOf<Result<AndroidFolderCatalogDto>>()
        val resolveResults = mutableListOf<Result<List<String>>>()
        val stateResults = mutableListOf<Result<String>>()

        host.listFolders(null) { catalogResults += it }
        host.resolveFolders(listOf("external_primary:10"), null) { resolveResults += it }
        host.libraryState { stateResults += it }
        pump()

        assertEquals(true, backend.lastLimited)
        val partial = catalogResults.single().getOrThrow()
        assertEquals(3L, partial.photoCount)
        assertEquals(2L, partial.videoCount)
        assertTrue(partial.folders.isEmpty())
        assertNull(partial.newestVideo)
        assertEquals(0L, partial.matchedVideoCount)
        assertNull(partial.newestMatchedVideo)

        assertEquals(0, backend.resolveCalls)
        assertEquals(
            WireNames.UNAUTHORIZED,
            (resolveResults.single().exceptionOrNull() as FlutterError).code,
        )
        assertEquals("state-1", stateResults.single().getOrThrow())
    }

    @Test
    fun unavailableCoverReturnsNullAndQueryOrSecurityErrorsMapCorrectly() {
        backend.coverBytes = null
        val nullCover = mutableListOf<Result<ByteArray?>>()
        host.requestCover("external_primary:7", 256L) { nullCover += it }
        pump()
        assertEquals(1, nullCover.size)
        assertTrue(nullCover.single().isSuccess)
        assertNull(nullCover.single().getOrThrow())

        backend.nextError = SecurityException("revoked")
        val securityCodes = mutableListOf<String>()
        host.requestCover("external_primary:7", 256L) {
            securityCodes += (it.exceptionOrNull() as FlutterError).code
        }
        pump()
        assertEquals(listOf(WireNames.UNAUTHORIZED), securityCodes)

        backend.nextError = LibraryQueryException("query failed")
        val queryCodes = mutableListOf<String>()
        host.listFolders(null) { queryCodes += (it.exceptionOrNull() as FlutterError).code }
        host.resolveFolders(listOf("external_primary:10"), null) {
            queryCodes += (it.exceptionOrNull() as FlutterError).code
        }
        host.libraryState { queryCodes += (it.exceptionOrNull() as FlutterError).code }
        pump()
        assertEquals(
            listOf(WireNames.UNKNOWN, WireNames.UNKNOWN, WireNames.UNKNOWN),
            queryCodes,
        )
    }

    @Test
    fun cancelAllRepliesOnceWithOperationCancelledEvenAfterWorkerDrains() {
        val codes = mutableListOf<String>()
        host.listFolders(null) { codes += (it.exceptionOrNull() as FlutterError).code }
        host.resolveFolders(listOf("external_primary:10"), null) {
            codes += (it.exceptionOrNull() as FlutterError).code
        }
        host.requestCover("external_primary:7", 256L) {
            codes += (it.exceptionOrNull() as FlutterError).code
        }
        host.libraryState { codes += (it.exceptionOrNull() as FlutterError).code }

        host.cancelAll()
        pump()

        assertEquals(
            listOf(
                WireNames.OPERATION_CANCELLED,
                WireNames.OPERATION_CANCELLED,
                WireNames.OPERATION_CANCELLED,
                WireNames.OPERATION_CANCELLED,
            ),
            codes,
        )
    }
}
