package com.dennycgan.waketok.playback

import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.*
import org.junit.Test

/** A decoder side that answers from [reply] at once, or never when it returns null. */
internal class FakeEngine : PreviewEngine {
    val captures = CopyOnWriteArrayList<Long>()
    val captured = Semaphore(0)
    val releases = AtomicInteger()
    @Volatile var reply: (Long) -> Capture? = { null }
    @Volatile var lastAnswer: ((Capture) -> Unit)? = null
    @Volatile override var durationMs: Long? = 10_000
    override val decoder = "hardware"
    @Volatile override var openMs: Long? = null

    override fun capture(positionMs: Long, answer: (Capture) -> Unit) {
        captures.add(positionMs)
        lastAnswer = answer
        reply(positionMs)?.let(answer)
        captured.release()
    }

    override fun release() {
        releases.incrementAndGet()
    }
}

internal fun frame(text: String, deltaMs: Long? = 0) = Capture.Frame(text.toByteArray(), deltaMs)

class PreviewPlayerTest {
    private val engine = FakeEngine()

    private fun ByteArray?.text() = this?.toString(Charsets.UTF_8)

    @Test fun anyFrameShownAfterTheSeekIsReturnedWithItsDistanceLogged() {
        val player = PreviewPlayer(engine, timeoutMs = 5_000)
        // A screen recording: the next frame is 2.5 s after the target.
        engine.reply = { frame("far", deltaMs = 2_500) }
        assertEquals("far", player.frameAt(5000).text())
        assertEquals("deltaMs=2500 decoder=hardware reason=frame", player.detail)
        // The first frame of the video is later than 0 s.
        engine.reply = { frame("first", deltaMs = 67) }
        assertEquals("first", player.frameAt(0).text())
        assertTrue(player.detail.startsWith("deltaMs=67 "))
        // The frame time is unknown.
        engine.reply = { frame("untimed", deltaMs = null) }
        assertEquals("untimed", player.frameAt(6000).text())
        assertTrue(player.detail.startsWith("deltaMs=na "))
        // The last frame, earlier than the target.
        engine.reply = { frame("last", deltaMs = -300) }
        assertEquals("last", player.frameAt(9950).text())
        assertNull(player.lastFrame())
        assertEquals(4, engine.captures.size)
    }

    @Test fun aFailedVideoIsNotOpenedAgain() {
        engine.reply = { Capture.Failed }
        val player = PreviewPlayer(engine, timeoutMs = 5_000)
        assertNull(player.frameAt(1000))
        assertNull(player.frameAt(2000))
        assertNull(player.frameAt(9950))
        assertNull(player.lastFrame())
        assertEquals(1, engine.captures.size)
        assertTrue(player.detail.endsWith("reason=failed"))
    }

    @Test fun aTimeoutIsNotAFailure() {
        val player = PreviewPlayer(engine, timeoutMs = 30)
        assertNull(player.frameAt(1000))
        assertTrue(player.detail.endsWith("reason=timeout"))
        // A late answer for the timed-out wait is ignored.
        engine.lastAnswer?.invoke(frame("late"))
        engine.reply = { position -> frame("f$position", deltaMs = 12) }
        assertEquals("f2000", player.frameAt(2000).text())
        assertEquals(2, engine.captures.size)
        assertEquals("deltaMs=12 decoder=hardware reason=frame", player.detail)
    }

    @Test fun cancelEndsTheWaitAtOnceAndFreesTheDecoder() {
        val player = PreviewPlayer(engine, timeoutMs = 10_000)
        var result: ByteArray? = "unset".toByteArray()
        val waiter = Thread { result = player.frameAt(1000) }
        val begin = System.nanoTime()
        waiter.start()
        assertTrue(engine.captured.tryAcquire(2, TimeUnit.SECONDS))
        player.cancel()
        waiter.join(2_000)
        assertFalse(waiter.isAlive)
        assertTrue((System.nanoTime() - begin) / 1_000_000 < 2_000)
        assertNull(result)
        assertTrue(player.detail.endsWith("reason=cancelled"))
        assertEquals(1, engine.releases.get())
        // Nothing after a cancel reaches the decoder.
        engine.lastAnswer?.invoke(frame("late"))
        assertNull(player.frameAt(2000))
        assertNull(player.lastFrame())
        assertEquals(1, engine.captures.size)
        player.release()
        assertNull(player.frameAt(3000))
    }

    @Test fun theEndStepsBackAfterThePictureTrackEnded() {
        engine.reply = { position -> if (position >= 9900) Capture.Ended else frame("f$position") }
        val player = PreviewPlayer(engine, timeoutMs = 5_000)
        assertNull(player.frameAt(9950))
        assertTrue(player.detail.endsWith("reason=ended"))
        assertEquals("f9750", player.lastFrame().text())
        assertEquals(listOf(9950L, 9900L, 9750L), engine.captures.toList())
    }

    @Test fun theEndStepsBackOnlyAfterEnded() {
        val player = PreviewPlayer(engine, timeoutMs = 30)
        assertNull(player.frameAt(9950))
        assertNull(player.lastFrame())
        assertEquals(1, engine.captures.size)
        engine.reply = { frame("end") }
        assertEquals("end", player.frameAt(9960).text())
        assertNull(player.lastFrame())
        assertEquals(2, engine.captures.size)
    }

    @Test fun theEndGivesUpWhenNoStepHasAFrame() {
        engine.reply = { Capture.Ended }
        val player = PreviewPlayer(engine, timeoutMs = 5_000)
        assertNull(player.frameAt(9950))
        assertNull(player.lastFrame())
        assertEquals(1 + LAST_FRAME_STEPS_MS.size, engine.captures.size)
        engine.durationMs = null
        assertNull(player.frameAt(9970))
        assertNull(player.lastFrame())
        assertEquals(2 + LAST_FRAME_STEPS_MS.size, engine.captures.size)
    }

    @Test fun theOpeningTimeIsLoggedOnce() {
        engine.reply = { position -> frame("f$position") }
        val player = PreviewPlayer(engine)
        player.frameAt(1000)
        assertFalse(player.detail.contains("openMs"))
        engine.openMs = 321
        player.frameAt(2000)
        assertEquals("deltaMs=0 decoder=hardware openMs=321 reason=frame", player.detail)
        player.frameAt(3000)
        assertFalse(player.detail.contains("openMs"))
    }
}
