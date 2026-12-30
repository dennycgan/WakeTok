package com.dennycgan.waketok.host

import android.os.CancellationSignal
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AndroidFilePathDto
import com.dennycgan.waketok.generated.FlutterError
import com.dennycgan.waketok.permission.LibraryAccess
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidMediaMutationHostTest {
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

    private class FakeBackend : MediaMutationHostBackend {
        var access: LibraryAccess = LibraryAccess.AUTHORIZED
        /** Relative path keyed by encoded MediaId; missing key or null value → not found. */
        var pathsById: MutableMap<String, String?> =
            mutableMapOf(
                "external_primary:1" to "DCIM/Camera/",
                "0000-0000:2" to "Movies/Trips/",
                "external_primary:9" to "/",
            )
        var relativePathCalls: Int = 0
        var lastMediaId: MediaId? = null

        override fun currentAccess(): LibraryAccess = access

        override fun relativePath(
            id: MediaId,
            signal: CancellationSignal?,
        ): String? {
            relativePathCalls++
            lastMediaId = id
            return if (pathsById.containsKey(id.encode())) {
                pathsById[id.encode()]
            } else {
                null
            }
        }
    }

    private val hostQueue = Queue()
    private val workerQueue = Queue()
    private val scope = CoroutineScope(SupervisorJob() + hostQueue)
    private val backend = FakeBackend()
    private val host =
        AndroidMediaMutationHost(
            backend = backend,
            scope = scope,
            worker = workerQueue,
            createSignal = { null },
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
    fun filePathUsesIsRemovableVolumeFromParsedMediaId() {
        val internal = mutableListOf<Result<AndroidFilePathDto>>()
        host.filePath("external_primary:1") { internal += it }
        pump()
        assertEquals(
            AndroidFilePathDto(onRemovableVolume = false, relativePath = "DCIM/Camera/"),
            internal.single().getOrThrow(),
        )
        assertEquals(MediaId("external_primary", 1L), backend.lastMediaId)

        val removable = mutableListOf<Result<AndroidFilePathDto>>()
        host.filePath("0000-0000:2") { removable += it }
        pump()
        assertEquals(
            AndroidFilePathDto(onRemovableVolume = true, relativePath = "Movies/Trips/"),
            removable.single().getOrThrow(),
        )
        assertEquals(MediaId("0000-0000", 2L), backend.lastMediaId)
    }

    @Test
    fun filePathKeepsVolumeRootSlashUnchanged() {
        val results = mutableListOf<Result<AndroidFilePathDto>>()
        host.filePath("external_primary:9") { results += it }
        pump()
        assertEquals("/", results.single().getOrThrow().relativePath)
    }

    @Test
    fun deniedPermissionReturnsUnauthorizedWithoutCallingBackend() {
        backend.access = LibraryAccess.DENIED
        val codes = mutableListOf<String>()
        host.filePath("external_primary:1") {
            codes += (it.exceptionOrNull() as FlutterError).code
        }
        pump()
        assertEquals(listOf(WireNames.UNAUTHORIZED), codes)
        assertEquals(0, backend.relativePathCalls)
    }

    @Test
    fun badIdentifierIsAssetUnavailableWithoutCallingBackend() {
        val codes = mutableListOf<String>()
        host.filePath("not-an-id") {
            codes += (it.exceptionOrNull() as FlutterError).code
        }
        pump()
        assertEquals(listOf(WireNames.ASSET_UNAVAILABLE), codes)
        assertEquals(0, backend.relativePathCalls)
    }

    @Test
    fun missingRelativePathIsAssetUnavailable() {
        backend.pathsById["external_primary:404"] = null
        val codes = mutableListOf<String>()
        host.filePath("external_primary:404") {
            codes += (it.exceptionOrNull() as FlutterError).code
        }
        pump()
        assertEquals(listOf(WireNames.ASSET_UNAVAILABLE), codes)
        assertEquals(1, backend.relativePathCalls)

        backend.pathsById.remove("external_primary:405")
        val missingRow = mutableListOf<String>()
        host.filePath("external_primary:405") {
            missingRow += (it.exceptionOrNull() as FlutterError).code
        }
        pump()
        assertEquals(listOf(WireNames.ASSET_UNAVAILABLE), missingRow)
    }

    @Test
    fun cancelAllRepliesOperationCancelledOnlyOnce() {
        val replies = mutableListOf<Result<AndroidFilePathDto>>()
        host.filePath("external_primary:1") { replies += it }
        host.cancelAll()
        pump()
        assertEquals(1, replies.size)
        assertEquals(
            WireNames.OPERATION_CANCELLED,
            (replies.single().exceptionOrNull() as FlutterError).code,
        )
    }

    @Test
    fun unfinishedMethodsReturnUnavailableWithoutCallingBackend() {
        val codes = mutableListOf<String>()
        fun capture(result: Result<*>) {
            codes += (result.exceptionOrNull() as FlutterError).code
        }

        host.listMoveTargets("external_primary:1") { capture(it) }
        host.moveAsset("external_primary:1", "external_primary:2") { capture(it) }
        host.cancelMove { capture(it) }
        host.deleteAsset("external_primary:1") { capture(it) }
        host.takeInterruptedMove { capture(it) }

        assertEquals(5, codes.size)
        assertTrue(codes.all { it == WireNames.UNKNOWN })
        assertEquals(0, backend.relativePathCalls)
    }

    @Test
    fun limitedAccessStillAllowsFilePath() {
        backend.access = LibraryAccess.LIMITED
        val results = mutableListOf<Result<AndroidFilePathDto>>()
        host.filePath("external_primary:1") { results += it }
        pump()
        assertTrue(results.single().isSuccess)
        assertEquals(1, backend.relativePathCalls)
    }
}
