package com.dennycgan.waketok.playback

import org.junit.Assert.*
import org.junit.Test

class PlaybackSystemStopTest {
    private val commands = mutableListOf<String>()
    private val phases = mutableListOf<Phase>()
    private var ticket = 0L
    private val output = object : PlaybackOutput {
        override fun prepare(ticket: Long, asset: String, position: Long, muted: Boolean, rate: Float) {
            this@PlaybackSystemStopTest.ticket = ticket
        }
        override fun stop() = Unit
        override fun play(ticket: Long, rewindIfNeeded: Boolean) { commands.add("play") }
        override fun pause(ticket: Long) { commands.add("pause") }
        override fun seek(ticket: Long, serial: Long, position: Long) = Unit
        override fun volume(muted: Boolean) { commands.add("volume $muted") }
        override fun speed(rate: Float) = Unit
        override fun userMute(muted: Boolean) { commands.add("user $muted") }
    }
    private val events = object : PlaybackEvents {
        override fun runtime(asset: String?, index: Long, phase: Phase, sample: Sample) { phases.add(phase) }
        override fun surface(asset: String?, geometry: Geometry?) = Unit
        override fun visible(asset: String, index: Long, epoch: Long) = Unit
        override fun systemStop(asset: String) { commands.add("system $asset") }
    }
    private val session = PlaybackSession(output, events) {}

    private fun loadReady(asset: String = "a") {
        session.load(asset, 0) {}
        session.ready(ticket, Sample())
    }

    private fun notices(asset: String = "a") = commands.count { it == "system $asset" }

    @Test fun notifiesOncePerPlayEvenWhenPauseRepeatsTheFocusLoss() {
        loadReady()
        session.play(false)
        session.observe(ticket, Sample(playing = true))
        assertTrue(session.systemStopped(ticket))
        assertEquals(1, notices())
        assertEquals(Phase.PAUSED, phases.last())
        // Dart answers with pause(); Media3 then reports AUDIO_FOCUS_LOSS again.
        session.pause()
        assertFalse(session.systemStopped(ticket))
        assertFalse(session.systemStopped(ticket))
        assertEquals(1, notices())
        session.play(true)
        assertTrue(session.systemStopped(ticket))
        assertEquals(2, notices())
    }

    @Test fun notifiesWhilePausedAndInTheBackground() {
        loadReady()
        session.play(false)
        session.pause()
        assertTrue(session.systemStopped(ticket))
        session.play(false)
        session.lifecycle(false)
        assertTrue(session.systemStopped(ticket))
        assertEquals(2, notices())
    }

    @Test fun staleTicketsAreIgnoredAndANewLoadClearsTheNotice() {
        loadReady()
        session.play(false)
        val old = ticket
        assertTrue(session.systemStopped(old))
        loadReady("b")
        assertFalse(session.systemStopped(old))
        assertEquals(1, notices())
        assertTrue(session.systemStopped(ticket))
        assertEquals(1, notices("b"))
        session.clear()
        assertFalse(session.systemStopped(ticket))
    }

    @Test fun callRefusalNotifiesOnceAndAnotherTapNotifiesAgain() {
        loadReady()
        // The player refused play() during a call and reported it.
        session.play(false)
        assertTrue(session.systemStopped(ticket))
        session.pause()
        assertFalse(session.systemStopped(ticket))
        session.play(false)
        assertTrue(session.systemStopped(ticket))
        assertEquals(2, notices())
    }

    @Test fun transientInterruptionPausesWithoutNoticeAndResumes() {
        loadReady()
        session.play(false)
        session.observe(ticket, Sample(1000, playing = true))
        assertEquals(Phase.PLAYING, phases.last())
        session.observe(ticket, Sample(1200, playing = false))
        assertEquals(Phase.PAUSED, phases.last())
        session.observe(ticket, Sample(1200, playing = true))
        assertEquals(Phase.PLAYING, phases.last())
        assertEquals(0, notices())
    }

    @Test fun mutingSilencesFirstAndUnmutingTakesFocusFirst() {
        session.mute(true)
        assertEquals(listOf("volume true", "user true"), commands)
        commands.clear()
        session.mute(false)
        assertEquals(listOf("user false", "volume false"), commands)
        commands.clear()
        session.suppress(true)
        session.mute(false)
        assertEquals(listOf("volume true", "user false", "volume true"), commands)
    }
}
