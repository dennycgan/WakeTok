package com.dennycgan.waketok.playback

import android.content.Context
import android.media.MediaCodecList
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.analytics.AnalyticsListener

private const val TAG = "WakeTokPlayback"

internal interface PlayerCallbacks {
    fun released(texture: VideoTexture, chargedTo: Long)
    fun ready(ticket: Long, sample: Sample, time: Long)
    fun progress(ticket: Long, sample: Sample)
    fun seekDone(ticket: Long, serial: Long, sample: Sample)
    fun geometry(ticket: Long, geometry: Geometry, codec: String)
    fun decoder(ticket: Long, hardware: Boolean?)
    fun frame(ticket: Long, time: Long)
    fun failure(ticket: Long, error: PlaybackFailure, sample: Sample?, trackCodec: String? = null)
    fun stoppedBySystem(ticket: Long, cause: StopCause)
}

@UnstableApi
internal class VideoPlayer(
    private val context: Context, private val callbacks: PlayerCallbacks, calls: CallState,
) {
    private val thread = HandlerThread("WakeTokPlayer").apply { start() }
    private val handler = Handler(thread.looper)
    private val outputs = PlayerOutputBinding<ExoPlayer, VideoTexture>(
        ::newPlayer,
        { exo, texture ->
            exo.setVideoSurface(texture.surface)
            // A detach timeout sets playerError before setVideoSurface returns.
            exo.playerError?.let { throw it }
        },
        ExoPlayer::release,
        callbacks::released,
    )
    private val player get() = outputs.player
    private var listener: Listener? = null
    private var current = 0L
    private var hasPlayed = false
    private var seekSerial: Long? = null
    private var seekAcknowledged = false
    private val decoders by lazy { MediaCodecList(MediaCodecList.ALL_CODECS).codecInfos }

    // Player thread only. Uses Media3's own focus and noisy handling.
    private val audio = AudioSwitch(object : AudioSwitch.Sink {
        override val playWhenReady get() = player?.playWhenReady == true

        override fun volume(level: Float) {
            player?.volume = level
        }

        override fun handleFocus(enabled: Boolean) {
            val exo = player ?: return
            exo.setAudioAttributes(AudioAttributes.DEFAULT, enabled)
            exo.setHandleAudioBecomingNoisy(enabled)
            Log.i(TAG, "audio focus=${if (enabled) "on" else "off"}")
        }

        override fun stopForCall() {
            val exo = player ?: return
            exo.pause()
            callbacks.stoppedBySystem(current, StopCause.CALL)
            callbacks.progress(current, exo.sample())
        }
    }, calls)

    private val tick = object : Runnable {
        override fun run() {
            val exo = player ?: return
            if (exo.isPlaying) {
                callbacks.progress(current, exo.sample())
                handler.postDelayed(this, 250)
            }
        }
    }

    private fun ExoPlayer.sample() = Sample(
        currentPosition.coerceAtLeast(0), duration.takeIf { it >= 0 }, isPlaying,
        playbackState == Player.STATE_BUFFERING && playWhenReady,
    )

    private fun newPlayer(): ExoPlayer {
        val factory = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
        return ExoPlayer.Builder(context, factory).setLooper(thread.looper).build().apply {
            repeatMode = Player.REPEAT_MODE_ONE
            setAudioAttributes(AudioAttributes.DEFAULT, false)
            setSeekParameters(SeekParameters.EXACT)
        }
    }

    private fun unlisten() {
        handler.removeCallbacks(tick)
        listener?.let {
            player?.removeListener(it)
            player?.removeAnalyticsListener(it)
        }
        listener = null
        seekSerial = null
        seekAcknowledged = false
    }

    fun begin(ticket: Long, requestTexture: () -> Unit) {
        handler.post {
            current = ticket
            unlisten()
            // An error callback from the previous item can still be queued on this looper.
            if (player?.playerError != null) discard(ticket, retainFrame = true)
            player?.pause()
            player?.stop()
            hasPlayed = false
            requestTexture()
        }
    }

    fun bind(
        ticket: Long, uri: Uri, texture: VideoTexture, position: Long, muted: Boolean, userMuted: Boolean,
        rate: Float,
    ) {
        handler.post {
            if (ticket != current) {
                callbacks.released(texture, ticket)
                return@post
            }
            val exo = try {
                outputs.bind(texture, ticket)
            } catch (error: Exception) {
                callbacks.failure(ticket, classifyPlaybackFailure(error), null)
                return@post
            }
            val active = Listener(ticket, exo, texture)
            listener = active
            exo.addListener(active)
            exo.addAnalyticsListener(active)
            try {
                // Also re-applies the switch when the binding created a new player.
                audio.attach(muted, userMuted)
                exo.setPlaybackSpeed(rate)
                exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
                    .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false).build()
                exo.setMediaItem(MediaItem.Builder().setUri(uri).setMediaId(ticket.toString()).build(), position)
                exo.prepare()
            } catch (error: RuntimeException) {
                fail(ticket, classifyPlaybackFailure(error))
            }
        }
    }

    private fun discard(ticket: Long, retainFrame: Boolean = false) {
        unlisten()
        outputs.discard(ticket, retainFrame)
    }

    private fun fail(ticket: Long, failure: PlaybackFailure, sample: Sample? = player?.sample()) {
        if (current != ticket) return
        // Once visible, keep the last frame available while Dart offers resume.
        // A subsequent bind releases it after the new output has taken over.
        val trackCodec = listener?.trackCodec
        discard(ticket, retainFrame = listener?.announced == true)
        callbacks.failure(ticket, failure, sample, trackCodec)
    }

    fun stop() {
        handler.post {
            val ticket = current
            current = 0L
            unlisten()
            val exo = player
            if (exo == null) {
                outputs.releaseDetached(ticket)
                return@post
            }
            exo.pause()
            exo.stop()
            exo.clearVideoSurface()
            if (exo.playerError != null) {
                discard(ticket)
            } else {
                exo.clearMediaItems()
                outputs.releaseDetached(ticket)
            }
        }
    }

    fun play(ticket: Long, rewind: Boolean) = command(ticket) { exo ->
        if (audio.blockedByCall()) {
            callbacks.stoppedBySystem(ticket, StopCause.CALL)
            callbacks.progress(ticket, exo.sample())
            return@command
        }
        if (needsRewind(rewind, exo.currentPosition, hasPlayed)) exo.seekTo(0)
        exo.play()
        callbacks.progress(ticket, exo.sample())
    }

    fun pause(ticket: Long) = command(ticket) { exo ->
        exo.pause()
        callbacks.progress(ticket, exo.sample())
    }

    fun seek(ticket: Long, serial: Long, position: Long) = command(ticket) { exo ->
        seekSerial = serial
        seekAcknowledged = false
        exo.seekTo(position)
        // The discontinuity from seekTo can be optimistic. Wait for the internal seek
        // command to run, and for READY, before reporting completion.
        exo.createMessage { _, _ ->
            handler.post {
                if (current == ticket && seekSerial == serial) {
                    seekAcknowledged = true
                    finishSeekIfReady(exo)
                }
            }
        }.send()
    }

    private fun finishSeekIfReady(exo: ExoPlayer) {
        val serial = seekSerial ?: return
        if (!seekAcknowledged || exo.playbackState != Player.STATE_READY) return
        seekSerial = null
        callbacks.seekDone(current, serial, exo.sample())
    }

    private fun command(ticket: Long, action: (ExoPlayer) -> Unit) {
        handler.post {
            if (current == ticket && listener != null) player?.let(action)
        }
    }

    fun volume(muted: Boolean) { handler.post { audio.silence(muted) } }
    fun userMute(muted: Boolean) { handler.post { audio.userMute(muted) } }
    fun speed(rate: Float) { handler.post { player?.setPlaybackSpeed(rate) } }

    fun close() {
        handler.post {
            discard(current)
            thread.quit()
        }
        // Engine teardown is the last opportunity to unregister Flutter textures.
        // The worker only posts to main and never waits for main to return.
        thread.join()
    }

    private inner class Listener(
        val ticket: Long, val exo: ExoPlayer, val texture: VideoTexture,
    ) : Player.Listener, AnalyticsListener {
        var announced = false
            private set
        private var audioDisabled = false
        private var transientLoss = false
        var trackCodec: String? = null
            private set

        override fun onTracksChanged(tracks: Tracks) {
            if (listener !== this) return
            audio.tracks(tracks.isTypeSelected(C.TRACK_TYPE_AUDIO))
            // Even if no decoder is selected, the extractor can identify a video track.
            val groups = tracks.groups.filter { it.type == C.TRACK_TYPE_VIDEO }
            var fallback: String? = null
            for (group in groups) {
                for (index in 0 until group.length) {
                    val codec = knownVideoCodec(group.getTrackFormat(index).sampleMimeType) ?: continue
                    if (group.isTrackSelected(index)) {
                        trackCodec = codec
                        return
                    }
                    if (fallback == null) fallback = codec
                }
            }
            if (fallback != null) trackCodec = fallback
        }

        override fun onEvents(player: Player, events: Player.Events) {
            if (listener !== this) return
            if (exo.playbackState == Player.STATE_READY) {
                if (!announced) {
                    if (exo.currentTracks.groups.none { it.type == C.TRACK_TYPE_VIDEO && it.isSelected }) {
                        handler.post { if (listener === this) fail(ticket, PlaybackFailure.UNSUPPORTED) }
                        return
                    }
                    announced = true
                    callbacks.ready(ticket, exo.sample(), SystemClock.elapsedRealtime())
                }
                finishSeekIfReady(exo)
            }
            if (exo.isPlaying) hasPlayed = true
            callbacks.progress(ticket, exo.sample())
            handler.removeCallbacks(tick)
            if (exo.isPlaying) handler.postDelayed(tick, 250)
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            if (listener !== this) return
            systemStopCause(playWhenReady, reason)?.let { callbacks.stoppedBySystem(ticket, it) }
        }

        override fun onPlaybackSuppressionReasonChanged(playbackSuppressionReason: Int) {
            if (listener !== this) return
            val lost = playbackSuppressionReason == Player.PLAYBACK_SUPPRESSION_REASON_TRANSIENT_AUDIO_FOCUS_LOSS
            if (lost == transientLoss) return
            transientLoss = lost
            Log.i(TAG, "audio transient=${if (lost) "start" else "end"}")
        }

        override fun onVideoSizeChanged(size: VideoSize) {
            if (listener !== this || size.width <= 0 || size.height <= 0) return
            val format = exo.videoFormat
            val rotation = if (texture.rotates) 0 else format?.rotationDegrees ?: 0
            callbacks.geometry(ticket, Geometry(texture.id, size.width, size.height,
                size.pixelWidthHeightRatio, rotation), format?.sampleMimeType ?: "unknown")
        }

        override fun onRenderedFirstFrame(eventTime: AnalyticsListener.EventTime, output: Any, renderTimeMs: Long) {
            if (listener === this && output === texture.surface) {
                onVideoSizeChanged(exo.videoSize)
                callbacks.frame(ticket, renderTimeMs)
            }
        }

        override fun onVideoDecoderInitialized(eventTime: AnalyticsListener.EventTime, decoderName: String,
            initializedTimestampMs: Long, initializationDurationMs: Long) {
            if (listener === this) {
                callbacks.decoder(ticket, decoders.firstOrNull { it.name == decoderName }?.isHardwareAccelerated)
            }
        }

        override fun onPlayerError(error: PlaybackException) {
            val sample = exo.sample()
            onTracksChanged(exo.currentTracks)
            val audioFailure = error is androidx.media3.exoplayer.ExoPlaybackException &&
                error.type == androidx.media3.exoplayer.ExoPlaybackException.TYPE_RENDERER &&
                error.rendererFormat?.sampleMimeType?.startsWith("audio/") == true
            handler.post {
                if (listener !== this) return@post
                val failure = classifyPlaybackFailure(error)
                if (audioFailure && !audioDisabled && failure == PlaybackFailure.UNSUPPORTED) {
                    audioDisabled = true
                    exo.trackSelectionParameters = exo.trackSelectionParameters.buildUpon()
                        .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).build()
                    exo.seekTo(sample.position)
                    exo.prepare()
                } else {
                    fail(ticket, failure, sample)
                }
            }
        }
    }

}
