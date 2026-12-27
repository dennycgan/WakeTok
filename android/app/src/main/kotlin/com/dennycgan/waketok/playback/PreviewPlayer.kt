package com.dennycgan.waketok.playback

import android.content.Context
import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.media.MediaCodecList
import android.net.Uri
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.os.Handler
import android.os.SystemClock
import android.view.Surface
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.analytics.AnalyticsListener
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.roundToInt

internal const val PREVIEW_TIMEOUT_MS = 3000L
private const val PREVIEW_JPEG_QUALITY = 75

// Media ahead of the target, by time, not by bytes: a key frame far before the target still
// loads, because the buffered time stays negative until the target is reached.
private const val PREVIEW_BUFFER_MS = 1000
private const val PREVIEW_START_BUFFER_MS = 250

// A paused player turns READY only after showing a frame, or after its picture track ended.
// The frame callback normally follows READY within milliseconds; this is the margin.
private const val READY_WITHOUT_FRAME_MS = 300L

/** Seek targets before the end, in ms, when the end request showed nothing. All in the end window. */
internal val LAST_FRAME_STEPS_MS = longArrayOf(100, 250, 500, 1000)

/**
 * What the decoder side answers for one target. Any frame shown after this seek is the answer,
 * with no time limit: the main player shows the same frame after the same exact seek. That is the
 * first frame at or after the target, which can be seconds later in a screen recording, or an
 * earlier frame when it is the last one of the picture track.
 */
internal sealed class Capture {
    /** [deltaMs] is the frame time minus the target, for the log; null when the time is unknown. */
    class Frame(val jpeg: ByteArray, val deltaMs: Long?) : Capture()

    /** The picture track ended without showing a frame for the target. */
    object Ended : Capture()

    /** The video cannot be opened or decoded here. */
    object Failed : Capture()
}

/** The decoder side of [PreviewPlayer]. Every call returns at once and may come from any thread. */
internal interface PreviewEngine {
    /** Shows the frame at [positionMs], opening the video on the first call. Answers at most once. */
    fun capture(positionMs: Long, answer: (Capture) -> Unit)

    /** Frees the player and GL at once. Safe more than once. */
    fun release()

    val durationMs: Long?
    val decoder: String
    val openMs: Long?
}

/** One wait for an answer: the answer, a timeout or a cancel, whichever comes first. */
internal class PendingCapture {
    private val latch = CountDownLatch(1)
    private val result = AtomicReference<Any?>(null)

    fun answer(capture: Capture) = settle(capture)

    fun cancel() = settle(CANCELLED)

    /** The answer, or null after a timeout or a cancel. Anything later is ignored. */
    fun await(timeoutMs: Long): Capture? {
        try {
            latch.await(timeoutMs, TimeUnit.MILLISECONDS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        settle(TIMED_OUT)
        return result.get() as? Capture
    }

    val cancelled get() = result.get() === CANCELLED

    private fun settle(value: Any) {
        if (result.compareAndSet(null, value)) latch.countDown()
    }

    private companion object {
        val CANCELLED = Any()
        val TIMED_OUT = Any()
    }
}

/**
 * Scrub previews from a second, paused player that stays open for one video (A3.4d).
 * Waits on the preview thread while the decoder side works on its own thread; returns on a frame,
 * a failure or a timeout. A failure is remembered until the video changes; a timeout is not.
 * [cancel] ends the wait at once and frees the decoder.
 */
internal class PreviewPlayer(
    private val engine: PreviewEngine,
    private val timeoutMs: Long = PREVIEW_TIMEOUT_MS,
    private val clock: () -> Long = { System.nanoTime() / 1_000_000 },
) : PreviewFrames {
    @Volatile private var cancelled = false
    @Volatile private var pending: PendingCapture? = null

    // Preview thread.
    private var failed = false
    private var last: Capture? = null
    private var openReported = false

    override var detail = ""
        private set

    override val durationMs get() = engine.durationMs

    override fun frameAt(positionMs: Long): ByteArray? {
        val capture = take(positionMs, timeoutMs)
        last = capture
        return (capture as? Capture.Frame)?.jpeg
    }

    /** Steps back from the end, but only after the picture track ended without showing a frame. */
    override fun lastFrame(): ByteArray? {
        if (last !is Capture.Ended) return null
        val duration = durationMs?.takeIf { it > 0 } ?: return null
        val deadline = clock() + timeoutMs
        for (step in LAST_FRAME_STEPS_MS) {
            val remaining = deadline - clock()
            if (remaining <= 0) break
            when (val capture = take((duration - step).coerceAtLeast(0), remaining)) {
                is Capture.Frame -> return capture.jpeg
                Capture.Ended -> continue
                else -> break
            }
        }
        return null
    }

    private fun take(positionMs: Long, budgetMs: Long): Capture? {
        if (cancelled || failed) {
            describe(null, if (failed) "failed" else "cancelled")
            return null
        }
        val wait = PendingCapture()
        pending = wait
        // cancel() may have run before it could see this wait.
        if (cancelled) wait.cancel() else engine.capture(positionMs, wait::answer)
        val capture = wait.await(budgetMs)
        pending = null
        if (capture is Capture.Failed) failed = true
        describe(capture, if (capture == null && wait.cancelled) "cancelled" else null)
        return capture
    }

    private fun describe(capture: Capture?, reason: String?) {
        val delta = (capture as? Capture.Frame)?.deltaMs
        val why = reason ?: when (capture) {
            is Capture.Frame -> "frame"
            Capture.Ended -> "ended"
            Capture.Failed -> "failed"
            null -> "timeout"
        }
        val open = engine.openMs?.takeIf { !openReported }?.let {
            openReported = true
            " openMs=$it"
        }.orEmpty()
        detail = "deltaMs=${delta ?: "na"} decoder=${engine.decoder}$open reason=$why"
    }

    override fun cancel() {
        cancelled = true
        pending?.cancel()
        engine.release()
    }

    override fun release() = cancel()
}

/**
 * The second player: paused, no sound, no subtitles, no audio focus, exact seeks, default decoder
 * choice with fallback. The decoder draws into a SurfaceTexture; GL scales the frame upright into
 * the preview box and reads it back. Everything here runs on [handler]'s thread, except the
 * frame-time listener, which runs on the player's internal thread.
 */
@UnstableApi
internal class ExoPreviewEngine(
    private val context: Context, private val uri: Uri, private val handler: Handler,
) : PreviewEngine, Player.Listener, AnalyticsListener, SurfaceTexture.OnFrameAvailableListener {
    @Volatile override var durationMs: Long? = null
        private set
    @Volatile override var decoder = "unknown"
        private set
    @Volatile override var openMs: Long? = null
        private set

    // Decoder thread.
    private var exo: ExoPlayer? = null
    private var canvas: PreviewCanvas? = null
    private var released = false
    private var failed = false
    private var openedAt = 0L
    private var target = -1L
    private var outcome: Capture? = null
    private var answer: ((Capture) -> Unit)? = null
    private var serial = 0L
    private val readyCheck = Runnable {
        if (!released && outcome == null && exo?.playbackState == Player.STATE_READY) settle(Capture.Ended)
    }

    // Frame times by release time, from the player's internal thread.
    private val shownAt = ConcurrentHashMap<Long, Long>()
    @Volatile private var currentSerial = 0L
    // Frames released before the current seek ran belong to an earlier target.
    @Volatile private var appliedNs = Long.MAX_VALUE

    override fun capture(positionMs: Long, answer: (Capture) -> Unit) {
        if (!handler.post { start(positionMs, answer) }) answer(Capture.Failed)
    }

    override fun release() {
        handler.postAtFrontOfQueue {
            released = true
            answer = null
            freeAll()
        }
    }

    private fun start(positionMs: Long, answer: (Capture) -> Unit) {
        if (released || failed) {
            answer(Capture.Failed)
            return
        }
        this.answer = answer
        val player = exo
        if (player == null) {
            open(positionMs)
            return
        }
        // A paused seek to the current millisecond does nothing in Media3, so never repeat it:
        // keep waiting, or repeat the answer already given for this target.
        if (positionMs == target) {
            outcome?.let { deliver(it) }
            return
        }
        seek(player, positionMs)
    }

    private fun open(positionMs: Long) {
        openedAt = SystemClock.elapsedRealtime()
        try {
            val surface = PreviewCanvas(handler, this).also { canvas = it }.surface
            val loadControl = DefaultLoadControl.Builder()
                .setBufferDurationsMs(PREVIEW_BUFFER_MS, PREVIEW_BUFFER_MS, PREVIEW_START_BUFFER_MS,
                    PREVIEW_START_BUFFER_MS)
                .setPrioritizeTimeOverSizeThresholds(true)
                .build()
            val renderers = DefaultRenderersFactory(context).setEnableDecoderFallback(true)
            val player = ExoPlayer.Builder(context, renderers)
                .setLooper(handler.looper)
                .setLoadControl(loadControl)
                .build()
            exo = player
            player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
                .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
                .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                .build()
            player.setSeekParameters(SeekParameters.EXACT)
            player.playWhenReady = false
            player.setVideoFrameMetadataListener { ptsUs, releaseNs, _, _ -> shownAt[releaseNs] = ptsUs }
            player.addListener(this)
            player.addAnalyticsListener(this)
            player.setVideoSurface(surface)
            target = positionMs
            appliedNs = 0L
            // Opens at the target, so the first frame is the one wanted.
            player.setMediaItem(MediaItem.fromUri(uri), positionMs)
            player.prepare()
        } catch (_: Exception) {
            fail()
        }
    }

    private fun seek(player: ExoPlayer, positionMs: Long) {
        handler.removeCallbacks(readyCheck)
        target = positionMs
        outcome = null
        shownAt.clear()
        val token = ++serial
        currentSerial = token
        appliedNs = Long.MAX_VALUE
        player.seekTo(positionMs)
        // Runs on the internal thread right after the seek, before any frame of the new target.
        player.createMessage { _, _ ->
            if (currentSerial == token) {
                appliedNs = System.nanoTime()
                handler.post { if (token == serial) checkReady() }
            }
        }.send()
    }

    private fun checkReady() {
        handler.removeCallbacks(readyCheck)
        if (released || outcome != null || appliedNs == Long.MAX_VALUE) return
        if (exo?.playbackState == Player.STATE_READY) handler.postDelayed(readyCheck, READY_WITHOUT_FRAME_MS)
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        if (playbackState == Player.STATE_READY) checkReady()
    }

    override fun onEvents(player: Player, events: Player.Events) {
        if (released) return
        if (durationMs == null) durationMs = player.duration.takeIf { it != C.TIME_UNSET && it > 0 }
    }

    override fun onFrameAvailable(surfaceTexture: SurfaceTexture) {
        if (released || failed) return
        val frameNs = try {
            surfaceTexture.updateTexImage()
            surfaceTexture.timestamp
        } catch (_: RuntimeException) {
            fail()
            return
        }
        val ptsUs = shownAt.remove(frameNs)
        if (openMs == null) openMs = SystemClock.elapsedRealtime() - openedAt
        // A frame of an earlier target, or a second frame for this one: never the answer.
        if (outcome != null || frameNs < appliedNs) return
        val player = exo ?: return
        // Any frame shown after this seek is the one the main player shows there.
        val deltaMs = ptsUs?.let { (it - target * 1000) / 1000 }
        val jpeg = try {
            checkNotNull(canvas).draw(surfaceTexture, displaySize(player))
        } catch (_: Exception) {
            fail()
            return
        }
        settle(Capture.Frame(jpeg, deltaMs))
    }

    /** VideoSize is already turned for rotation; the texture transform turns the picture. */
    private fun displaySize(player: ExoPlayer): Pair<Int, Int> {
        val size = player.videoSize
        if (size.width > 0 && size.height > 0) {
            val ratio = size.pixelWidthHeightRatio.takeIf { it.isFinite() && it > 0f } ?: 1f
            return (size.width * ratio).roundToInt() to size.height
        }
        val format = player.videoFormat ?: return 0 to 0
        return if (format.rotationDegrees % 180 != 0) format.height to format.width else format.width to format.height
    }

    override fun onPlayerError(error: PlaybackException) {
        if (!released) fail()
    }

    override fun onVideoDecoderInitialized(
        eventTime: AnalyticsListener.EventTime, decoderName: String, initializedTimestampMs: Long,
        initializationDurationMs: Long,
    ) {
        decoder = when (codecs.firstOrNull { it.name == decoderName }?.isHardwareAccelerated) {
            true -> "hardware"
            false -> "software"
            null -> "unknown"
        }
    }

    private fun settle(capture: Capture) {
        handler.removeCallbacks(readyCheck)
        outcome = capture
        deliver(capture)
    }

    private fun deliver(capture: Capture) {
        val pendingAnswer = answer ?: return
        answer = null
        pendingAnswer(capture)
    }

    /** Remembered until the video changes; the decoder is freed now. */
    private fun fail() {
        if (failed) return
        failed = true
        settle(Capture.Failed)
        freeAll()
    }

    /** Player first, then the canvas: Surface and SurfaceTexture, GL, EGL. */
    private fun freeAll() {
        handler.removeCallbacks(readyCheck)
        exo?.let {
            try {
                it.release()
            } catch (_: RuntimeException) {
            }
        }
        exo = null
        canvas?.release()
        canvas = null
        shownAt.clear()
    }

    private companion object {
        val codecs by lazy { MediaCodecList(MediaCodecList.ALL_CODECS).codecInfos.toList() }
    }
}

// y is flipped on output so glReadPixels returns the top row first, as Bitmap expects.
private const val VERTEX_SHADER = """
attribute vec4 aFramePosition;
uniform mat4 uTexTransform;
varying vec2 vTexCoords;
void main() {
  gl_Position = vec4(aFramePosition.x, -aFramePosition.y, 0.0, 1.0);
  vTexCoords = (uTexTransform * vec4(aFramePosition.xy * 0.5 + 0.5, 0.0, 1.0)).xy;
}
"""

private const val FRAGMENT_SHADER = """
#extension GL_OES_EGL_image_external : require
precision mediump float;
uniform samplerExternalOES uTexSampler;
varying vec2 vTexCoords;
void main() {
  gl_FragColor = texture2D(uTexSampler, vTexCoords);
}
"""

/**
 * EGL and GL on the decoder thread. The decoder draws into [surface]; [draw] scales the latched
 * frame into the preview box with the SurfaceTexture transform and returns a JPEG.
 */
@UnstableApi
private class PreviewCanvas(handler: Handler, listener: SurfaceTexture.OnFrameAvailableListener) {
    private var display: EGLDisplay? = null
    private var context: EGLContext? = null
    private var placeholder: EGLSurface? = null
    private var program: GlProgram? = null
    private var inputTexture = 0
    private var outputTexture = 0
    private var framebuffer = 0
    private var width = 0
    private var height = 0
    private var texture: SurfaceTexture? = null
    private var output: Surface? = null
    private val matrix = FloatArray(16)

    val surface: Surface get() = checkNotNull(output)

    init {
        try {
            val eglDisplay = GlUtil.getDefaultEglDisplay().also { display = it }
            val eglContext = GlUtil.createEglContext(eglDisplay).also { context = it }
            placeholder = GlUtil.createFocusedPlaceholderEglSurface(eglContext, eglDisplay)
            inputTexture = GlUtil.createExternalTexture()
            program = GlProgram(VERTEX_SHADER, FRAGMENT_SHADER).apply {
                setBufferAttribute("aFramePosition", GlUtil.getNormalizedCoordinateBounds(),
                    GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
            }
            val surfaceTexture = SurfaceTexture(inputTexture).also { texture = it }
            surfaceTexture.setOnFrameAvailableListener(listener, handler)
            output = Surface(surfaceTexture)
        } catch (error: Exception) {
            release()
            throw error
        }
    }

    fun draw(surfaceTexture: SurfaceTexture, size: Pair<Int, Int>): ByteArray {
        val (w, h) = fitWithin(size.first, size.second)
        check(w > 0 && h > 0)
        check(focus())
        if (framebuffer == 0 || w != width || h != height) {
            deleteTarget()
            outputTexture = GlUtil.createTexture(w, h, false)
            framebuffer = GlUtil.createFboForTexture(outputTexture)
            width = w
            height = h
        }
        GlUtil.focusFramebufferUsingCurrentContext(framebuffer, w, h)
        surfaceTexture.getTransformMatrix(matrix)
        val glProgram = checkNotNull(program)
        glProgram.use()
        glProgram.setSamplerTexIdUniform("uTexSampler", inputTexture, 0)
        glProgram.setFloatsUniform("uTexTransform", matrix)
        glProgram.bindAttributesAndUniforms()
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        val pixels = ByteBuffer.allocateDirect(w * h * 4).order(ByteOrder.nativeOrder())
        GLES20.glReadPixels(0, 0, w, h, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels)
        GlUtil.checkGlError()
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        try {
            pixels.rewind()
            bitmap.copyPixelsFromBuffer(pixels)
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, PREVIEW_JPEG_QUALITY, out)
            return out.toByteArray()
        } finally {
            bitmap.recycle()
        }
    }

    /** Makes this canvas's EGL context current; only one canvas lives on the thread at a time. */
    private fun focus(): Boolean {
        val eglDisplay = display ?: return false
        val eglContext = context ?: return false
        val eglSurface = placeholder ?: return false
        GlUtil.focusEglSurface(eglDisplay, eglContext, eglSurface, 1, 1)
        return true
    }

    private fun deleteTarget() {
        if (framebuffer != 0) quietly { GlUtil.deleteFbo(framebuffer) }
        if (outputTexture != 0) quietly { GlUtil.deleteTexture(outputTexture) }
        framebuffer = 0
        outputTexture = 0
    }

    /** Surface and SurfaceTexture, then GL objects, then EGL. Safe after a partial setup. */
    fun release() {
        quietly { output?.release() }
        output = null
        quietly {
            texture?.setOnFrameAvailableListener(null)
            texture?.release()
        }
        texture = null
        quietly { focus() }
        quietly { program?.delete() }
        program = null
        deleteTarget()
        if (inputTexture != 0) quietly { GlUtil.deleteTexture(inputTexture) }
        inputTexture = 0
        quietly { GlUtil.destroyEglSurface(display, placeholder) }
        quietly { GlUtil.destroyEglContext(display, context) }
        placeholder = null
        context = null
        display = null
    }

    private inline fun quietly(block: () -> Unit) {
        try {
            block()
        } catch (_: Exception) {
        }
    }
}
