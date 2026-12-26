package com.dennycgan.waketok.playback

import androidx.media3.common.Player

/** Reads whether a cellular call is active. Replaceable for tests. */
internal fun interface CallState {
    fun inCall(): Boolean
}

internal enum class StopCause(val label: String) { FOCUS_LOSS("focus"), NOISY("noisy"), CALL("call") }

/** Which pauses come from the system rather than from Dart. Transient focus loss is not one. */
internal fun systemStopCause(playWhenReady: Boolean, reason: Int): StopCause? = when {
    playWhenReady -> null
    reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_FOCUS_LOSS -> StopCause.FOCUS_LOSS
    reason == Player.PLAY_WHEN_READY_CHANGE_REASON_AUDIO_BECOMING_NOISY -> StopCause.NOISY
    else -> null
}

/**
 * Audio state on the player thread. Audio focus and unplugged-headphone handling share one
 * switch: the user has not muted, and the current item has a selected audio track.
 * Transition suppression only changes the volume (ADR-032).
 *
 * Media3 treats a delayed focus grant as granted, and the system answers that way during a
 * phone call. So a video with sound must not start while a call is active.
 */
internal class AudioSwitch(private val sink: Sink, private val calls: CallState) {
    interface Sink {
        val playWhenReady: Boolean
        fun volume(level: Float)
        fun handleFocus(enabled: Boolean)
        fun stopForCall()
    }

    private var silent = false
    private var userMuted = false
    private var hasAudio = false
    private var applied: Boolean? = null

    val enabled get() = !userMuted && hasAudio

    /** A new item, possibly on a new player: apply volume and switch again. */
    fun attach(silent: Boolean, userMuted: Boolean) {
        this.silent = silent
        this.userMuted = userMuted
        hasAudio = false
        applied = null
        sink.volume(level())
        apply()
    }

    fun silence(value: Boolean) {
        silent = value
        sink.volume(level())
    }

    fun userMute(value: Boolean) {
        userMuted = value
        apply()
    }

    fun tracks(audioSelected: Boolean) {
        hasAudio = audioSelected
        apply()
    }

    /** Whether play must be refused: a video with sound during a phone call. */
    fun blockedByCall() = enabled && calls.inCall()

    private fun level() = if (silent) 0f else 1f

    private fun apply() {
        val value = enabled
        if (value == applied) return
        applied = value
        // Stop before focus handling starts, so the player never asks for focus in a call.
        if (value && sink.playWhenReady && calls.inCall()) sink.stopForCall()
        sink.handleFocus(value)
    }
}
