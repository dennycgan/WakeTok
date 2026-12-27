package com.dennycgan.waketok.playback

import androidx.media3.common.Player
import org.junit.Assert.*
import org.junit.Test

class AudioSwitchTest {
    private val commands = mutableListOf<String>()
    private var playing = false
    private var inCall = false
    private val switch = AudioSwitch(object : AudioSwitch.Sink {
        override val playWhenReady get() = playing
        override fun volume(level: Float) { commands.add("volume $level") }
        override fun handleFocus(enabled: Boolean) { commands.add("focus $enabled") }
        override fun stopForCall() {
            playing = false
            commands.add("stop")
        }
    }) { inCall }

    @Test fun focusFollowsUserMuteAndAudioTrackButNotSuppression() {
        for (userMuted in listOf(false, true)) {
            for (hasAudio in listOf(false, true)) {
                for (suppressed in listOf(false, true)) {
                    switch.attach(suppressed || userMuted, userMuted)
                    switch.tracks(hasAudio)
                    val expected = !userMuted && hasAudio
                    assertEquals("muted=$userMuted audio=$hasAudio suppressed=$suppressed",
                        expected, switch.enabled)
                    assertEquals(if (expected) "focus true" else "focus false",
                        commands.last { it.startsWith("focus") })
                    assertEquals(if (suppressed || userMuted) "volume 0.0" else "volume 1.0",
                        commands.last { it.startsWith("volume") })
                }
            }
        }
    }

    @Test fun unchangedValuesAreNotAppliedAgain() {
        switch.attach(silent = false, userMuted = false)
        switch.tracks(true)
        switch.tracks(true)
        switch.userMute(false)
        switch.silence(true)
        switch.silence(false)
        assertEquals(listOf("volume 1.0", "focus false", "focus true", "volume 0.0", "volume 1.0"), commands)
    }

    @Test fun newItemOrPlayerReappliesEverything() {
        switch.attach(silent = true, userMuted = true)
        commands.clear()
        switch.attach(silent = true, userMuted = true)
        assertEquals(listOf("volume 0.0", "focus false"), commands)
        switch.tracks(true)
        switch.userMute(false)
        commands.clear()
        switch.attach(silent = false, userMuted = false)
        assertEquals(listOf("volume 1.0", "focus false"), commands)
    }

    @Test fun soundInACallIsRefusedButSilentPlaybackIsNot() {
        inCall = true
        switch.attach(silent = false, userMuted = false)
        assertFalse(switch.blockedByCall())
        switch.tracks(true)
        assertTrue(switch.blockedByCall())
        switch.userMute(true)
        assertFalse(switch.blockedByCall())
        inCall = false
        switch.userMute(false)
        assertFalse(switch.blockedByCall())
    }

    @Test fun unmutingWhilePlayingInACallStopsBeforeFocusHandlingStarts() {
        inCall = true
        switch.attach(silent = true, userMuted = true)
        switch.tracks(true)
        playing = true
        commands.clear()
        switch.userMute(false)
        assertEquals(listOf("stop", "focus true"), commands)
        switch.userMute(true)
        playing = true
        inCall = false
        commands.clear()
        switch.userMute(false)
        assertEquals(listOf("focus true"), commands)
    }

    @Test fun unmutingWhilePausedInACallDoesNotStop() {
        inCall = true
        switch.attach(silent = true, userMuted = true)
        switch.tracks(true)
        commands.clear()
        switch.userMute(false)
        assertEquals(listOf("focus true"), commands)
    }

    @Test fun onlyFocusLossAndNoisyAreSystemStops() {
        assertEquals(StopCause.FOCUS_LOSS,
            systemStopCause(false, Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS))
        assertEquals(StopCause.NOISY,
            systemStopCause(false, Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY))
        assertNull(systemStopCause(true, Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS))
        assertNull(systemStopCause(false, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST))
        assertNull(systemStopCause(false, Player.PLAY_WHEN_READY_CHANGE_REASON_END_OF_MEDIA_ITEM))
        assertNull(systemStopCause(false, Player.PLAY_WHEN_READY_CHANGE_REASON_REMOTE))
    }
}
