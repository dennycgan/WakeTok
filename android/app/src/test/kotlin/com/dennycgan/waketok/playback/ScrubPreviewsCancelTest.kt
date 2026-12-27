package com.dennycgan.waketok.playback

import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.After
import org.junit.Assert.*
import org.junit.Test

/** close() while a frame is being taken, with a real preview thread and [PreviewPlayer]. */
class ScrubPreviewsCancelTest {
    private val worker = Executors.newSingleThreadExecutor()
    private val mainQueue = LinkedBlockingQueue<Runnable>()
    private val engines = mutableMapOf<String, MutableList<FakeEngine>>()
    private val replies = mutableMapOf<String, MutableList<String?>>()
    private val logs = mutableListOf<String>()
    @Volatile private var beforeOpen: () -> Unit = {}

    private val previews = ScrubPreviews<String>(
        { source ->
            beforeOpen()
            val engine = FakeEngine()
            if (source.startsWith("good")) engine.reply = { position -> frame("$source@$position") }
            synchronized(engines) { engines.getOrPut(source) { mutableListOf() }.add(engine) }
            PreviewPlayer(engine, timeoutMs = 10_000)
        },
        worker::execute,
        { mainQueue.put(it) },
        { System.nanoTime() / 1_000_000 },
        { synchronized(logs) { logs.add(it) } },
    )

    @After fun stop() {
        worker.shutdownNow()
    }

    private fun engine(source: String, index: Int = 0) = synchronized(engines) { engines.getValue(source)[index] }
    private fun opened(source: String) = synchronized(engines) { engines[source]?.size ?: 0 }

    private fun request(name: String, source: String, position: Long) =
        previews.request(source, position) { bytes ->
            replies.getOrPut(name) { mutableListOf() }.add(bytes?.toString(Charsets.UTF_8))
        }

    /** Runs main-thread work until [name] is answered. */
    private fun awaitReply(name: String) {
        val deadline = System.nanoTime() + 2_000_000_000L
        while (replies[name] == null) {
            val left = deadline - System.nanoTime()
            assertTrue("no reply for $name", left > 0)
            mainQueue.poll(left, TimeUnit.NANOSECONDS)?.run()
        }
    }

    @Test fun closeStopsTheFrameAtOnceAndTheNextVideoWorks() {
        val begin = System.nanoTime()
        request("busy", "slow", 1000)
        val slow = waitForEngine("slow")
        assertTrue(slow.captured.tryAcquire(2, TimeUnit.SECONDS))
        previews.close()
        // Cancelled on the main thread, without waiting for the preview thread.
        assertEquals(1, slow.releases.get())
        awaitReply("busy")
        assertTrue((System.nanoTime() - begin) / 1_000_000 < 2_000)
        assertEquals(listOf<String?>(null), replies["busy"])
        // A late answer from the cancelled decoder changes nothing.
        slow.lastAnswer?.invoke(frame("late"))
        request("next", "good-b", 2000)
        awaitReply("next")
        assertEquals(listOf("good-b@2000"), replies["next"])
        assertEquals(1, slow.captures.size)
        // The cancelled result was not cached: the same video opens again.
        request("again", "slow", 1000)
        assertEquals(2, waitForEngine("slow", 2).let { opened("slow") })
        previews.dispose()
        awaitReply("again")
        assertEquals(listOf<String?>(null), replies["again"])
        assertTrue(replies.values.all { it.size == 1 })
        assertTrue(synchronized(logs) { logs.any { it.contains("reason=cancelled") } })
    }

    @Test fun closeWhileTheFileOpensStillCancelsIt() {
        val opening = CountDownLatch(1)
        val proceed = CountDownLatch(1)
        beforeOpen = {
            opening.countDown()
            proceed.await(2, TimeUnit.SECONDS)
        }
        request("busy", "good-a", 1000)
        assertTrue(opening.await(2, TimeUnit.SECONDS))
        previews.close()
        beforeOpen = {}
        proceed.countDown()
        awaitReply("busy")
        assertEquals(listOf<String?>(null), replies["busy"])
        val engine = engine("good-a")
        assertEquals(0, engine.captures.size)
        assertTrue(engine.releases.get() >= 1)
        request("after", "good-a", 1000)
        awaitReply("after")
        assertEquals(listOf("good-a@1000"), replies["after"])
    }

    private fun waitForEngine(source: String, count: Int = 1): FakeEngine {
        val deadline = System.nanoTime() + 2_000_000_000L
        while (opened(source) < count) {
            assertTrue("$source not opened", System.nanoTime() < deadline)
            Thread.sleep(5)
        }
        return engine(source, count - 1)
    }
}
