package com.dennycgan.waketok.host

import com.dennycgan.waketok.generated.FlutterError
import com.dennycgan.waketok.generated.PresentationFileSizeDto
import com.dennycgan.waketok.image.ImageStorageException
import com.dennycgan.waketok.library.LibraryUnauthorizedException
import java.io.IOException
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AssetRequestsTest {
    // Drive worker completion and host delivery independently, without clocks or Android.
    private class Queue : CoroutineDispatcher() {
        private val tasks = ArrayDeque<Runnable>()

        override fun dispatch(context: CoroutineContext, block: Runnable) {
            tasks.addLast(block)
        }

        fun drain(newestFirst: Boolean = false) {
            while (tasks.isNotEmpty()) {
                val next = if (newestFirst) tasks.removeLast() else tasks.removeFirst()
                next.run()
            }
        }
    }

    private val host = Queue()
    private val worker = Queue()
    private val scope = CoroutineScope(SupervisorJob() + host)
    private val published = mutableListOf<String>()
    private val discarded = mutableListOf<String>()
    private val replies = mutableListOf<String>()
    private var stops = 0
    private val requests = AssetRequests<String>(
        scope,
        worker,
        publish = { _, path -> published.add(path) },
        discard = { discarded.add(it) },
    )

    @After
    fun tearDown() {
        scope.cancel()
        worker.drain()
        host.drain()
    }

    private fun start(id: String, work: () -> String) {
        requests.start(
            id,
            reply = { result ->
                replies += result.fold({ it }, { (it as FlutterError).code })
            },
            stop = { stops++ },
            read = { work() },
        )
    }

    @Test
    fun successRepliesOnHostOnceAndLaterCancelDoesNothing() {
        start("first") { "preview" }
        worker.drain()
        assertTrue(replies.isEmpty())
        host.drain()
        requests.cancel("first")
        assertEquals(listOf("preview"), replies)
        assertEquals(replies, published)
        assertEquals(0, stops)
        assertTrue(discarded.isEmpty())
    }

    @Test
    fun cancelBeforeWorkerStartsStopsOnlyThatRequest() {
        start("first") { error("cancelled before work") }
        start("second") { "other" }
        requests.cancel("first")
        requests.cancel("first")
        worker.drain()
        host.drain()
        assertEquals(listOf("operationCancelled", "other"), replies)
        assertEquals(listOf("other"), published)
        assertEquals(1, stops)
    }

    @Test
    fun replacementWinsWhenTheOldResultArrivesLast() {
        start("same") { "old" }
        worker.drain()
        start("same") { "new" }
        worker.drain()
        host.drain(newestFirst = true)
        assertEquals(listOf("operationCancelled", "new"), replies)
        assertEquals(listOf("new"), published)
        assertEquals(listOf("old"), discarded)
        assertEquals(1, stops)
    }

    @Test
    fun overlayAndSheetReceiveTheirOwnSizeForTheSameAssetInReverseOrder() {
        val sizes = AssetRequests<PresentationFileSizeDto>(scope, worker, replaceSameAsset = false)
        val received = mutableListOf<Pair<String, Long?>>()
        fun query(caller: String, bytes: Long) {
            sizes.start(
                "same",
                reply = { received += caller to it.getOrThrow().fileSizeBytes },
                stop = { stops++ },
                read = { PresentationFileSizeDto("same", fileSizeBytes = bytes) },
            )
        }

        query("overlay", 100L)
        query("sheet", 200L)
        worker.drain(newestFirst = true)
        assertTrue(received.isEmpty())
        host.drain()
        sizes.cancelAll()
        assertEquals(listOf("sheet" to 200L, "overlay" to 100L), received)
        assertEquals(0, stops)
    }

    @Test
    fun teardownRepliesOnceToEachIndependentReadIncludingQueuedResults() {
        val sizes = AssetRequests<PresentationFileSizeDto>(scope, worker, replaceSameAsset = false)
        fun query(caller: String) {
            sizes.start(
                "same",
                reply = { replies += caller + "-" + (it.exceptionOrNull() as FlutterError).code },
                stop = { stops++ },
                read = { PresentationFileSizeDto("same", fileSizeBytes = 100L) },
            )
        }

        query("overlay")
        worker.drain()
        query("sheet")
        assertTrue(replies.isEmpty())
        sizes.cancelAll()
        assertEquals(2, replies.size)
        scope.cancel()
        worker.drain()
        host.drain()
        assertEquals(listOf("overlay-operationCancelled", "sheet-operationCancelled"), replies.sorted())
        assertEquals(2, stops)
    }

    @Test
    fun lateCancellationAfterWritingDiscardsOnlyTheUnpublishedFile() {
        start("same") { "cached" }
        worker.drain()
        host.drain()
        start("same") { "draft" }
        worker.drain()
        requests.cancel("same")
        host.drain()
        assertEquals(listOf("cached", "operationCancelled"), replies)
        assertEquals(listOf("cached"), published)
        assertEquals(listOf("draft"), discarded)
    }

    @Test
    fun teardownStopsAllOutstandingRequestsOnce() {
        start("first") { "first" }
        start("second") { "second" }
        worker.drain()
        requests.cancelAll()
        scope.cancel()
        host.drain()
        assertEquals(listOf("operationCancelled", "operationCancelled"), replies)
        assertEquals(2, stops)
        assertEquals(setOf("first", "second"), discarded.toSet())
        assertTrue(published.isEmpty())
    }

    @Test
    fun failureAndWorkerCancellationEachReplyOnceWithoutPublishing() {
        start("missing") { throw IOException() }
        start("cancelled") { throw CancellationException() }
        worker.drain()
        host.drain()
        assertEquals(listOf("assetUnavailable", "operationCancelled"), replies)
        assertTrue(published.isEmpty())
    }

    @Test
    fun assetErrorsUseDartWireNames() {
        assertEquals("operationCancelled", mapAssetFailure(CancellationException()).code)
        assertEquals("unauthorized", mapAssetFailure(LibraryUnauthorizedException()).code)
        assertEquals("unauthorized", mapAssetFailure(SecurityException()).code)
        assertEquals("assetUnavailable", mapAssetFailure(IOException()).code)
        assertEquals("insufficientStorage", mapAssetFailure(ImageStorageException()).code)
        val unsupported = flutterError(WireNames.UNSUPPORTED_MEDIA, "Not a photo")
        assertEquals("unsupportedMedia", mapAssetFailure(unsupported).code)
    }
}
