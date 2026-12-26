package com.dennycgan.waketok.playback

import android.content.Context
import android.media.AudioManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.media3.common.util.UnstableApi
import io.flutter.view.TextureRegistry

private const val TAG = "WakeTokPlayback"

internal data class VideoSource(val uri: Uri, val internalStorage: Boolean)

@UnstableApi
internal class AndroidPlayback(
    context: Context,
    private val textures: TextureRegistry,
    events: PlaybackEvents,
    private val source: (String) -> VideoSource?,
) : PlaybackOutput, PlayerCallbacks {
    private val main = Handler(Looper.getMainLooper())
    private val audioManager = context.applicationContext.getSystemService(AudioManager::class.java)
    // Only the system phone app sets MODE_IN_CALL. Internet calls are not checked, by decision.
    private val worker = VideoPlayer(context.applicationContext, this) {
        audioManager?.mode == AudioManager.MODE_IN_CALL
    }
    private val allocated = mutableSetOf<VideoTexture>()
    private var closed = false
    private var trace: PlaybackLog? = null
    private var loadStart = 0L
    private var muteValue = false
    private var userMuteValue = false
    private var rateValue = 1f
    private var deferredSeek: Pair<Long, Long>? = null
    private var boundTicket: Long? = null

    val session = PlaybackSession(this, events) { timeout -> main.postDelayed(timeout, 450) }

    fun load(asset: String, index: Long, callback: Completion) {
        val startNs = SystemClock.elapsedRealtimeNanos()
        loadStart = SystemClock.elapsedRealtime()
        session.load(asset, index, callback)
        loadStart = 0L
        trace?.measure(startNs)
    }

    private fun PlaybackLog.measure(startNs: Long) {
        maxMainNs = maxOf(maxMainNs, SystemClock.elapsedRealtimeNanos() - startNs)
    }

    private fun finishLog(error: PlaybackFailure?) {
        trace?.finish(error)
        trace = null
    }

    private fun post(ticket: Long, action: () -> Unit) {
        main.post {
            if (closed) return@post
            val start = SystemClock.elapsedRealtimeNanos()
            action()
            trace?.takeIf { it.ticket == ticket }?.apply {
                measure(start)
                if (firstMs != null && readyMs != null) finishLog(null)
            }
        }
    }

    override fun prepare(ticket: Long, asset: String, position: Long, muted: Boolean, rate: Float) {
        finishLog(PlaybackFailure.CANCELLED)
        boundTicket = null
        deferredSeek = null
        muteValue = muted
        rateValue = rate
        val start = loadStart
        loadStart = 0
        var failure = PlaybackFailure.UNAVAILABLE
        val video = try {
            source(asset)
        } catch (_: SecurityException) {
            failure = PlaybackFailure.UNAUTHORIZED
            null
        } catch (_: IllegalArgumentException) {
            null
        }
        val storage = when (video?.internalStorage) {
            true -> "internal"
            false -> "sd"
            null -> "unknown"
        }
        // Decoder recovery is not a new Dart load or a first-frame benchmark sample.
        if (start != 0L) trace = PlaybackLog(ticket, storage, start)
        // Stop first. Allocate only when the worker reaches this request so fast swipes
        // cannot queue textures behind a slow decoder.
        worker.begin(ticket) {
            post(ticket) {
                if (session.owns(ticket)) {
                    if (video == null) {
                        failOnMain(ticket, failure, null)
                    } else {
                        val texture = try {
                            VideoTexture.create(textures)
                        } catch (_: RuntimeException) {
                            failOnMain(ticket, PlaybackFailure.UNKNOWN, null)
                            return@post
                        }
                        allocated.add(texture)
                        worker.bind(ticket, video.uri, texture, position, muteValue, userMuteValue, rateValue)
                        boundTicket = ticket
                        deferredSeek?.let { (serial, target) -> worker.seek(ticket, serial, target) }
                        deferredSeek = null
                    }
                }
            }
        }
    }

    override fun stop() {
        finishLog(PlaybackFailure.CANCELLED)
        boundTicket = null
        deferredSeek = null
        worker.stop()
    }

    override fun play(ticket: Long, rewindIfNeeded: Boolean) = worker.play(ticket, rewindIfNeeded)
    override fun pause(ticket: Long) = worker.pause(ticket)
    override fun seek(ticket: Long, serial: Long, position: Long) {
        if (boundTicket == ticket) worker.seek(ticket, serial, position)
        else deferredSeek = serial to position
    }
    override fun volume(muted: Boolean) {
        muteValue = muted
        worker.volume(muted)
    }
    override fun userMute(muted: Boolean) {
        userMuteValue = muted
        worker.userMute(muted)
    }
    override fun speed(rate: Float) {
        rateValue = rate
        worker.speed(rate)
    }

    override fun stoppedBySystem(ticket: Long, cause: StopCause) = post(ticket) {
        val notified = session.systemStopped(ticket)
        Log.i(TAG, "audio stop=${cause.label} notified=$notified")
    }

    override fun released(texture: VideoTexture, chargedTo: Long) = post(chargedTo) {
        if (allocated.remove(texture)) texture.release()
    }

    override fun ready(ticket: Long, sample: Sample, time: Long) = post(ticket) {
        trace?.takeIf { it.ticket == ticket }?.apply { readyMs = elapsed(time) }
        session.ready(ticket, sample)
    }

    override fun progress(ticket: Long, sample: Sample) = post(ticket) { session.observe(ticket, sample) }

    override fun seekDone(ticket: Long, serial: Long, sample: Sample) = post(ticket) {
        session.observe(ticket, sample)
        session.seekDone(ticket, serial)
    }

    override fun geometry(ticket: Long, geometry: Geometry, codec: String) = post(ticket) {
        trace?.takeIf { it.ticket == ticket }?.apply {
            this.geometry = geometry
            // Only log known media types, never arbitrary container metadata.
            this.codec = knownVideoCodec(codec) ?: this.codec
        }
        session.geometry(ticket, geometry)
    }

    override fun decoder(ticket: Long, hardware: Boolean?) = post(ticket) {
        trace?.takeIf { it.ticket == ticket }?.decoder = when (hardware) {
            true -> "hardware"
            false -> "software"
            null -> "unknown"
        }
    }

    override fun frame(ticket: Long, time: Long) = post(ticket) {
        trace?.takeIf { it.ticket == ticket && it.firstMs == null }?.apply { firstMs = elapsed(time) }
        session.firstFrame(ticket)
    }

    override fun failure(ticket: Long, error: PlaybackFailure, sample: Sample?, trackCodec: String?) =
        post(ticket) {
            trace?.takeIf { it.ticket == ticket && it.codec == "unknown" }?.apply {
                codec = knownVideoCodec(trackCodec) ?: "unknown"
            }
            failOnMain(ticket, error, sample)
        }

    private fun failOnMain(ticket: Long, error: PlaybackFailure, sample: Sample?) {
        if (trace?.ticket == ticket) finishLog(error)
        session.failed(ticket, error, sample)
    }

    fun close() {
        session.dispose()
        closed = true
        worker.close()
        main.removeCallbacksAndMessages(null)
        allocated.forEach { it.release() }
        allocated.clear()
    }

}
