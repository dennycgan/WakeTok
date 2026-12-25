package com.dennycgan.waketok.playback

import org.junit.Assert.*
import org.junit.Test

class PlaybackSessionTest {
    private val commands = mutableListOf<String>()
    private val phases = mutableListOf<Phase>()
    private val samples = mutableListOf<Sample>()
    private val seeks = mutableListOf<Long>()
    private val timeouts = mutableListOf<() -> Unit>()
    private val results = mutableListOf<PlaybackFailure?>()
    private var ticket = 0L
    private val output = object : PlaybackOutput {
        override fun prepare(ticket: Long, asset: String, position: Long, muted: Boolean, rate: Float) {
            this@PlaybackSessionTest.ticket = ticket
            commands.add("prepare $asset $position $muted")
        }
        override fun stop() { commands.add("stop") }
        override fun play(ticket: Long, rewindIfNeeded: Boolean) { commands.add("play $rewindIfNeeded") }
        override fun pause(ticket: Long) { commands.add("pause") }
        override fun seek(ticket: Long, serial: Long, position: Long) { seeks.add(serial) }
        override fun volume(muted: Boolean) { commands.add("mute $muted") }
        override fun speed(rate: Float) { commands.add("speed $rate") }
    }
    private val events = object : PlaybackEvents {
        override fun runtime(asset: String?, index: Long, phase: Phase, sample: Sample) {
            phases.add(phase)
            samples.add(sample)
        }
        override fun surface(asset: String?, geometry: Geometry?) { commands.add("surface $asset") }
        override fun visible(asset: String, index: Long, epoch: Long) { commands.add("frame $asset $index $epoch") }
        override fun systemStop(asset: String) { commands.add("system $asset") }
    }
    private val session = PlaybackSession(output, events) { timeouts.add(it) }
    private val size = Geometry(1, 640, 360, 1f, 0)

    private fun load(asset: String = "a") = session.load(asset, 3) { results.add(it) }
    private fun ready() = session.ready(ticket, Sample())

    @Test fun coalescedLoadAndReadyReload() {
        load()
        load()
        assertEquals(1, commands.count { it.startsWith("prepare") })
        ready()
        ready()
        session.cancel("a")
        load()
        assertEquals(2, commands.count { it.startsWith("prepare") })
        assertEquals(listOf(null, null), results)
    }

    @Test fun cancellationReplacementClearAndDisposalCompleteOnce() {
        load()
        val first = ticket
        session.cancel("other")
        load("b")
        session.ready(first, Sample())
        session.cancel("b")
        load()
        session.clear()
        load()
        session.dispose()
        assertEquals(List(4) { PlaybackFailure.CANCELLED }, results)
        assertFalse(session.owns(first))
    }

    @Test fun failedLoadAndTimeoutPermitFreshRequest() {
        for (error in PlaybackFailure.entries) {
            load()
            session.failed(ticket, error, null)
            session.failed(ticket, error, null)
        }
        load()
        ready()
        assertEquals(PlaybackFailure.entries.toList() + listOf(null), results)
        assertEquals(listOf("assetUnavailable", "unauthorized", "unsupportedMedia",
            "operationCancelled", "unknown"), PlaybackFailure.entries.map { it.wire })
    }

    @Test fun outputTimeoutRetiresPlayerBeforeBothTexturesAndNextBindCreatesPlayer() {
        var created = 0
        val binding = PlayerOutputBinding<Int, String>(
            { ++created },
            { _, texture -> if (texture == "second") throw java.util.concurrent.TimeoutException() },
            { id -> commands.add("release player $id") },
            { texture, _ -> commands.add("release $texture") },
        )
        assertEquals(1, binding.bind("first", 1))
        assertThrows(java.util.concurrent.TimeoutException::class.java) { binding.bind("second", 2) }
        assertNull(binding.player)
        assertEquals(listOf("release player 1", "release second", "release first"), commands)
        assertEquals(2, binding.bind("third", 3))
        assertEquals(2, binding.bind("fourth", 4))
        assertEquals("release third", commands.last())
    }

    @Test fun notifyThenFrameAndFrameThenNotify() {
        for (notifyFirst in listOf(true, false)) {
            load()
            ready()
            val previous = ticket
            session.notifySurface("other")
            commands.clear()
            if (notifyFirst) session.notifySurface("a") else session.firstFrame(ticket)
            session.geometry(ticket, size)
            if (notifyFirst) session.firstFrame(ticket) else session.notifySurface("a")
            session.firstFrame(ticket)
            session.position("a", 8)
            session.notifySurface("a")
            assertEquals(listOf("surface a", "frame a 3 0", "frame a 8 0"), commands)
            load()
            session.notifySurface("a")
            session.firstFrame(previous)
            session.geometry(ticket, size)
            assertEquals(2, commands.count { it.startsWith("frame") })
            ready()
        }
    }

    @Test fun navigationMatchesAssetAndEpochAndIsConsumedOnlyByPlay() {
        load()
        session.intent("other", true, false)
        session.play(false)
        ready()
        assertEquals("play false", commands.last())
        session.intent("a", true, false)
        session.play(true)
        assertEquals("play false", commands.last())
        session.play(false)
        assertEquals("play true", commands.last())
        session.play(false)
        assertEquals("play false", commands.last())
        session.intent("a", true, true)
        session.play(false)
        assertEquals("play false", commands.last())
        session.intent("a", true, false)
        session.clear()
        load()
        ready()
        session.play(false)
        assertEquals("play false", commands.last())
        assertFalse(needsRewind(true, 0, false))
        assertTrue(needsRewind(true, 1, false))
        assertTrue(needsRewind(true, 0, true))
    }

    @Test fun seekSupersessionTimeoutAndCompletionAreExclusive() {
        val replies = mutableListOf<PlaybackFailure?>()
        fun seek() = session.seek(500) { replies.add(it) }
        seek()
        load()
        ready()
        seek()
        seek()
        session.seekDone(ticket, seeks.first())
        session.seekDone(ticket, seeks.last())
        timeouts.forEach { it() }
        seek()
        timeouts.last()()
        session.seekDone(ticket, seeks.last())
        seek()
        load()
        seek()
        session.clear()
        timeouts.forEach { it() }
        val cancelled = PlaybackFailure.CANCELLED
        assertEquals(listOf(null, cancelled, null, null, cancelled, cancelled), replies)
    }

    @Test fun muteSurvivesClearAndComposesWithSuppression() {
        session.suppress(true)
        session.mute(false)
        session.mute(true)
        session.suppress(false)
        assertEquals(List(4) { "mute true" }, commands)
        session.clear()
        load()
        assertEquals("prepare a 0 true", commands.last())
        session.mute(false)
        assertEquals("mute false", commands.last())
    }

    @Test fun progressIgnoresStaleTicketsAndPauseCancelsPendingPlay() {
        load()
        session.play(false)
        session.pause()
        ready()
        assertFalse(commands.any { it.startsWith("play") })
        session.play(false)
        session.observe(ticket, Sample(20, buffering = true))
        session.observe(ticket, Sample(40, playing = true))
        val old = ticket
        session.clear()
        session.observe(old, Sample(100))
        assertEquals(listOf(Phase.LOADING, Phase.LOADING, Phase.PAUSED, Phase.WAITING_FOR_MEDIA,
            Phase.PLAYING, Phase.IDLE), phases)
        assertEquals(0L, samples.last().position)
    }

    @Test fun readyFailureWhilePlayingWaitsForTapAndRestoresPosition() {
        load()
        ready()
        session.play(false)
        session.failed(ticket, PlaybackFailure.UNKNOWN, Sample(800))
        assertEquals("system a", commands.last())
        session.pause()
        session.play(false)
        assertEquals("prepare a 800 false", commands.last())
        session.failed(ticket, PlaybackFailure.UNKNOWN, Sample())
        assertEquals(2, commands.count { it == "system a" })
        session.lifecycle(true)
        assertEquals(2, commands.count { it.startsWith("prepare") })
        assertEquals(listOf(null), results)
    }

    @Test fun recoveryKeepsLastFrameUntilOutputChangesAndRejectsLateFrames() {
        load()
        ready()
        session.notifySurface("a")
        session.geometry(ticket, size)
        session.firstFrame(ticket)
        val original = ticket
        commands.clear()
        session.failed(original, PlaybackFailure.UNKNOWN, Sample(300))
        assertFalse(commands.contains("surface null"))
        session.lifecycle(true)
        session.firstFrame(original)
        session.geometry(ticket, size.copy(texture = 2))
        assertFalse(commands.any { it.startsWith("frame") })
        session.firstFrame(ticket)
        assertEquals("frame a 3 0", commands.last())
        session.failed(ticket, PlaybackFailure.UNKNOWN, null)
        assertTrue(commands.contains("surface null"))
        session.lifecycle(true)
        assertEquals(1, commands.count { it.startsWith("prepare") })
    }

    @Test fun pausedOrBackgroundFailureRecoversWithoutStartingPlayback() {
        for (started in listOf(true, false)) {
            session.lifecycle(true)
            load()
            ready()
            session.lifecycle(started)
            session.failed(ticket, PlaybackFailure.UNKNOWN, Sample(500))
            session.lifecycle(true)
            assertEquals("prepare a 500 false", commands.last())
            ready()
            assertFalse(commands.contains("system a"))
            assertFalse(commands.any { it.startsWith("play") })
        }
    }

    @Test fun seekAfterErrorRecoversOnceAndPlayContinuesFromTheRequestedPosition() {
        load()
        ready()
        session.failed(ticket, PlaybackFailure.UNKNOWN, Sample(800))
        session.intent("a", true, false)
        commands.clear()
        val replies = mutableListOf<PlaybackFailure?>()
        session.seek(3100) { replies.add(it) }
        assertEquals(listOf(null), replies)
        assertEquals(listOf("prepare a 3100 false"), commands)
        session.play(false)
        session.ready(ticket, Sample(3100))
        assertEquals(listOf("prepare a 3100 false", "play false"), commands)
        assertTrue(seeks.isEmpty())
        assertTrue(timeouts.isEmpty())
    }

    @Test fun seekAfterFailedRecoveryKeepsTheNewPositionWhilePaused() {
        load()
        ready()
        session.pause()
        session.failed(ticket, PlaybackFailure.UNKNOWN, Sample(800))
        session.lifecycle(true)
        session.failed(ticket, PlaybackFailure.UNKNOWN, null)
        commands.clear()
        val replies = mutableListOf<PlaybackFailure?>()
        session.seek(2400) { replies.add(it) }
        assertEquals(listOf(null), replies)
        session.ready(ticket, Sample(2400))
        assertEquals(listOf("prepare a 2400 false"), commands)
        assertEquals(Phase.PAUSED, phases.last())
        assertEquals(2400L, samples.last().position)
        assertTrue(seeks.isEmpty())
    }
}
