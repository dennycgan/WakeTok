package com.dennycgan.waketok.playback

import org.junit.Assert.*
import org.junit.Test

class ScrubPreviewsTest {
    private val workerQueue = ArrayDeque<Runnable>()
    private val mainQueue = ArrayDeque<Runnable>()
    private val events = mutableListOf<String>()
    private val logs = mutableListOf<String>()
    private val replies = mutableMapOf<String, MutableList<String?>>()
    private val failOpen = mutableSetOf<String>()
    private var frameResult: (String, Long) -> ByteArray? = { source, position -> "$source@$position".toByteArray() }
    private var lastResult: (String) -> ByteArray? = { "$it@last".toByteArray() }
    private var duration: Long? = 10_000

    private val previews = ScrubPreviews<String>(
        { source ->
            if (source in failOpen) throw IllegalArgumentException()
            events.add("open $source")
            object : PreviewFrames {
                override val durationMs get() = duration
                override fun frameAt(positionMs: Long): ByteArray? {
                    events.add("frame $source $positionMs")
                    return frameResult(source, positionMs)
                }
                override fun lastFrame(): ByteArray? {
                    events.add("last $source")
                    return lastResult(source)
                }
                override fun release() { events.add("release $source") }
            }
        },
        { workerQueue.addLast(it) },
        { mainQueue.addLast(it) },
        { 0L },
        { logs.add(it) },
    )

    private fun request(name: String, source: String?, position: Long) =
        previews.request(source, position) { bytes ->
            replies.getOrPut(name) { mutableListOf() }.add(bytes?.toString(Charsets.UTF_8))
        }

    private fun runWorker() { workerQueue.removeFirst().run() }
    private fun runMain() { mainQueue.removeFirst().run() }
    private fun drain() {
        while (workerQueue.isNotEmpty() || mainQueue.isNotEmpty()) {
            if (workerQueue.isNotEmpty()) runWorker() else runMain()
        }
    }

    @Test fun onlyTheNewestWaitingRequestRunsAndEachIsAnsweredOnce() {
        request("first", "a", 1000)
        request("second", "a", 2000)
        request("third", "a", 3000)
        assertEquals(mapOf("second" to listOf<String?>(null)), replies)
        drain()
        assertEquals(listOf("a@1000"), replies["first"])
        assertEquals(listOf<String?>(null), replies["second"])
        assertEquals(listOf("a@3000"), replies["third"])
        assertEquals(listOf("open a", "frame a 1000", "frame a 3000"), events)
    }

    @Test fun theSameVideoReusesTheFileAndANewVideoReplacesIt() {
        request("one", "a", 1000)
        drain()
        request("two", "a", 2000)
        drain()
        request("three", "b", 2000)
        drain()
        assertEquals(listOf("open a", "frame a 1000", "frame a 2000", "release a", "open b", "frame b 2000"), events)
        assertTrue(logs[0].endsWith("fresh=true"))
        assertTrue(logs[1].endsWith("fresh=false"))
        assertTrue(logs[2].endsWith("fresh=true"))
    }

    @Test fun closeDuringExtractionWaitsReleasesAfterwardsAndDropsTheResult() {
        request("busy", "a", 1000)
        request("waiting", "a", 2000)
        previews.close()
        assertEquals(listOf<String?>(null), replies["waiting"])
        runWorker()
        assertEquals(listOf("open a", "frame a 1000"), events)
        drain()
        assertEquals(listOf<String?>(null), replies["busy"])
        assertEquals(listOf("open a", "frame a 1000", "release a"), events)
        request("after", "a", 3000)
        drain()
        assertEquals(listOf("a@3000"), replies["after"])
        assertEquals("open a", events[3])
    }

    @Test fun requestAfterCloseWhileBusyRunsOnceTheOldOneEnds() {
        request("old", "a", 1000)
        previews.close()
        request("new", "b", 2000)
        drain()
        assertEquals(listOf<String?>(null), replies["old"])
        assertEquals(listOf("b@2000"), replies["new"])
    }

    @Test fun disposeAnswersEverythingAndRefusesLaterRequests() {
        request("busy", "a", 1000)
        request("waiting", "a", 2000)
        previews.dispose()
        request("late", "a", 3000)
        previews.close()
        drain()
        assertEquals(listOf<String?>(null), replies["busy"])
        assertEquals(listOf<String?>(null), replies["waiting"])
        assertEquals(listOf<String?>(null), replies["late"])
        assertEquals(listOf("open a", "frame a 1000", "release a"), events)
    }

    @Test fun theEndFallsBackToTheLastFrameOnlyInTheLastSecond() {
        frameResult = { _, _ -> null }
        request("end", "a", 9950)
        drain()
        assertEquals(listOf("a@last"), replies["end"])
        assertTrue(logs.last().contains("end=true"))
        request("middle", "a", 5000)
        drain()
        assertEquals(listOf<String?>(null), replies["middle"])
        assertEquals(1, events.count { it == "last a" })
        lastResult = { null }
        // Distinct positions: a repeated 9950 would be answered from the cache.
        request("both fail", "a", 9960)
        drain()
        assertEquals(listOf<String?>(null), replies["both fail"])
        duration = null
        request("no duration", "a", 9970)
        drain()
        assertEquals(listOf<String?>(null), replies["no duration"])
        assertEquals(2, events.count { it == "last a" })
    }

    @Test fun failuresAnswerNull() {
        request("no video", null, 1000)
        request("negative", "a", -1)
        failOpen.add("bad")
        request("cannot open", "bad", 1000)
        drain()
        frameResult = { _, _ -> throw IllegalStateException() }
        request("throws", "a", 1000)
        drain()
        for (name in listOf("no video", "negative", "cannot open", "throws")) {
            assertEquals(name, listOf<String?>(null), replies[name])
        }
        assertTrue(logs.all { it.contains("result=null") })
    }

    private fun decodes(source: String, position: Long) = events.count { it == "frame $source $position" }

    @Test fun repeatedRequestsDecodeOnceAndHitsAreLogged() {
        request("first", "a", 4000)
        drain()
        request("again", "a", 4000)
        request("third", "a", 4000)
        assertTrue(workerQueue.isEmpty() && mainQueue.isEmpty())
        assertEquals(listOf("a@4000"), replies["again"])
        assertEquals(listOf("a@4000"), replies["third"])
        assertEquals(1, decodes("a", 4000))
        assertTrue(logs[0].contains("cached=false"))
        assertTrue(logs[1].contains("cached=true") && logs[1].contains("result=frame"))
        assertEquals(3, logs.size)
        request("other video", "b", 4000)
        drain()
        assertEquals(listOf("b@4000"), replies["other video"])
        assertEquals(1, decodes("b", 4000))
    }

    @Test fun aHitAnswersAtOnceWhileAnotherFrameIsBeingDecoded() {
        request("cached", "a", 1000)
        drain()
        request("busy", "a", 2000)
        request("hit", "a", 1000)
        assertEquals(listOf("a@1000"), replies["hit"])
        assertNull(replies["busy"])
        drain()
        assertEquals(listOf("a@2000"), replies["busy"])
        assertEquals(1, decodes("a", 1000))
    }

    @Test fun aHitLeavesTheWaitingRequestAlone() {
        request("cached", "a", 1000)
        drain()
        request("busy", "a", 2000)
        request("waiting", "a", 3000)
        request("hit", "a", 1000)
        drain()
        assertEquals(listOf("a@1000"), replies["hit"])
        assertEquals(listOf("a@2000"), replies["busy"])
        assertEquals(listOf("a@3000"), replies["waiting"])
    }

    @Test fun aWaitingRequestForTheFrameJustDecodedIsAnsweredFromTheCache() {
        request("busy", "a", 2000)
        request("same", "a", 2000)
        drain()
        assertEquals(listOf("a@2000"), replies["busy"])
        assertEquals(listOf("a@2000"), replies["same"])
        assertEquals(1, decodes("a", 2000))
        assertTrue(workerQueue.isEmpty() && mainQueue.isEmpty())
        assertTrue(logs.last().contains("cached=true"))
        request("next", "a", 3000)
        drain()
        assertEquals(listOf("a@3000"), replies["next"])
    }

    @Test fun failuresAreNotCached() {
        frameResult = { _, _ -> null }
        request("fail", "a", 5000)
        drain()
        frameResult = { source, position -> "$source@$position".toByteArray() }
        request("retry", "a", 5000)
        drain()
        assertEquals(listOf<String?>(null), replies["fail"])
        assertEquals(listOf("a@5000"), replies["retry"])
        assertEquals(2, decodes("a", 5000))
    }

    @Test fun theLeastRecentlyUsedFrameLeavesWhenFull() {
        for (second in 0 until PREVIEW_CACHE_SIZE) {
            request("fill $second", "a", second * 1000L)
            drain()
        }
        request("touch first", "a", 0)
        request("one more", "a", PREVIEW_CACHE_SIZE * 1000L)
        drain()
        request("first again", "a", 0)
        request("second again", "a", 1000)
        drain()
        assertEquals(1, decodes("a", 0))
        assertEquals(2, decodes("a", 1000))
        assertEquals(listOf("a@0"), replies["first again"])
        assertEquals(listOf("a@1000"), replies["second again"])
    }

    @Test fun closeAndVideoChangeDecodeAgain() {
        request("one", "a", 1000)
        drain()
        previews.close()
        request("after close", "a", 1000)
        drain()
        assertEquals(2, decodes("a", 1000))
        assertTrue(logs.last().endsWith("fresh=true"))
        request("other", "b", 1000)
        drain()
        previews.close()
        request("back", "a", 1000)
        drain()
        assertEquals(3, decodes("a", 1000))
        assertEquals(listOf("a@1000"), replies["back"])
    }

    @Test fun aLateResultAfterCloseIsNotCachedAndEveryRequestAnswersOnce() {
        request("late", "a", 1000)
        previews.close()
        drain()
        request("again", "a", 1000)
        drain()
        assertEquals(listOf<String?>(null), replies["late"])
        assertEquals(listOf("a@1000"), replies["again"])
        assertEquals(2, decodes("a", 1000))
        request("hit", "a", 1000)
        previews.dispose()
        request("disposed", "a", 1000)
        drain()
        assertEquals(listOf("a@1000"), replies["hit"])
        assertEquals(listOf<String?>(null), replies["disposed"])
        assertTrue(replies.values.all { it.size == 1 })
    }

    @Test fun endWindowAndFitting() {
        assertTrue(isEndRequest(9000, 10_000))
        assertTrue(isEndRequest(12_000, 10_000))
        assertFalse(isEndRequest(8999, 10_000))
        assertFalse(isEndRequest(9950, null))
        assertFalse(isEndRequest(0, 0))
        assertEquals(160 to 90, fitWithin(1920, 1080))
        assertEquals(158 to 280, fitWithin(1080, 1920))
        assertEquals(160 to 280, fitWithin(320, 560))
        assertEquals(100 to 50, fitWithin(100, 50))
        assertEquals(1 to 280, fitWithin(2, 4000))
    }
}
