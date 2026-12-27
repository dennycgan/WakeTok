package com.dennycgan.waketok.playback

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.media3.common.util.UnstableApi
import java.util.concurrent.Executors

internal const val PREVIEW_MAX_WIDTH = 160
internal const val PREVIEW_MAX_HEIGHT = 280
internal const val END_WINDOW_MS = 1000L
// Each JPEG is under 10 KB, so the cache stays under 1 MB.
internal const val PREVIEW_CACHE_SIZE = 64

/**
 * One open video file for scrub previews. Called on the preview thread only, except [cancel],
 * which may be called from any thread while [frameAt] or [lastFrame] is running.
 */
internal interface PreviewFrames {
    val durationMs: Long?
    fun frameAt(positionMs: Long): ByteArray?
    fun lastFrame(): ByteArray?
    fun release()

    /** Stops the frame in progress at once and frees the decoder; later calls return null. */
    fun cancel() {}

    /** Extra fields for the preview log line about the last call, or empty. */
    val detail: String get() = ""
}

/** Dart asks for "duration minus 0.05 s" in the last second; the picture track can end earlier. */
internal fun isEndRequest(positionMs: Long, durationMs: Long?) =
    durationMs != null && durationMs > 0 && positionMs >= durationMs - END_WINDOW_MS

/** Fits a frame inside the preview box, keeping the ratio. Never enlarges. Integer rounding. */
internal fun fitWithin(width: Int, height: Int): Pair<Int, Int> {
    if (width <= 0 || height <= 0 || (width <= PREVIEW_MAX_WIDTH && height <= PREVIEW_MAX_HEIGHT)) {
        return width to height
    }
    fun scaled(side: Int, target: Int, limiting: Int) =
        maxOf(1L, (2L * side * target + limiting) / (2L * limiting)).toInt()
    return if (PREVIEW_MAX_WIDTH.toLong() * height <= PREVIEW_MAX_HEIGHT.toLong() * width) {
        PREVIEW_MAX_WIDTH to scaled(height, PREVIEW_MAX_WIDTH, width)
    } else {
        scaled(width, PREVIEW_MAX_HEIGHT, height) to PREVIEW_MAX_HEIGHT
    }
}

/**
 * Scrub preview frames for the current video, without touching the player.
 *
 * Entry points and replies run on the main thread; extraction runs on one preview thread.
 * One request runs at a time. A newer request replaces a waiting one, which gets null.
 * Every request is answered exactly once. One open file is reused for the same source. [close]
 * cancels the open file at once, which ends any extraction in progress; the file is released
 * on the preview thread afterwards, and a result that still arrives is dropped.
 *
 * Dart repeats the same second while the finger rests, so successful frames are kept by
 * source and requested milliseconds, least recently used first out. A hit answers at once
 * on the main thread and leaves the running and waiting requests alone. A waiting request
 * checks the cache again when its turn comes, since the frame it wants may just have been
 * decoded. [close] empties it.
 */
internal class ScrubPreviews<S : Any>(
    private val open: (S) -> PreviewFrames?,
    private val worker: (Runnable) -> Unit,
    private val main: (Runnable) -> Unit,
    private val clock: () -> Long,
    private val log: (String) -> Unit,
) {
    private class Request<S>(val source: S, val positionMs: Long, val reply: (ByteArray?) -> Unit)

    // Main thread.
    private var busy = false
    private var waiting: Request<S>? = null
    // Written on main, also read on the preview thread. With [active] it makes sure that either
    // close() sees a file just opened, or the preview thread sees the close.
    @Volatile private var generation = 0L
    private var disposed = false

    // Set on the preview thread, cancelled from main.
    @Volatile private var active: PreviewFrames? = null
    private val cache = object : LinkedHashMap<Pair<S, Long>, ByteArray>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Pair<S, Long>, ByteArray>?) =
            size > PREVIEW_CACHE_SIZE
    }

    // Preview thread.
    private var opened: Pair<S, PreviewFrames>? = null

    fun request(source: S?, positionMs: Long, reply: (ByteArray?) -> Unit) {
        if (disposed || source == null || positionMs < 0) {
            reply(null)
            return
        }
        val next = Request(source, positionMs, reply)
        if (answerFromCache(next)) return
        if (busy) {
            waiting?.reply?.invoke(null)
            waiting = next
            return
        }
        start(next)
    }

    private fun answerFromCache(request: Request<S>): Boolean {
        val begin = clock()
        val bytes = cache[request.source to request.positionMs] ?: return false
        log("preview ms=${clock() - begin} result=frame cached=true")
        request.reply(bytes)
        return true
    }

    private fun start(request: Request<S>) {
        busy = true
        val started = generation
        worker {
            val bytes = extract(request, started)
            main { finish(request, started, bytes) }
        }
    }

    private fun finish(request: Request<S>, started: Long, bytes: ByteArray?) {
        busy = false
        // A result that returns after close() belongs to a released file: drop it, never cache it.
        val result = if (started == generation && !disposed) bytes else null
        if (result != null) cache[request.source to request.positionMs] = result
        request.reply(result)
        val next = waiting ?: return
        waiting = null
        if (!answerFromCache(next)) start(next)
    }

    /** Video changed, feed cleared, or app in the background. */
    fun close() {
        if (disposed) return
        generation++
        cache.clear()
        waiting?.reply?.invoke(null)
        waiting = null
        cancelActive()
        worker { releaseOpened() }
    }

    private fun cancelActive() {
        try {
            active?.cancel()
        } catch (_: Exception) {
        }
    }

    /** Engine teardown. The caller shuts the preview thread down after this. */
    fun dispose() {
        close()
        disposed = true
    }

    private fun extract(request: Request<S>, started: Long): ByteArray? {
        val begin = clock()
        var fresh = false
        var end = false
        var frames = opened?.takeIf { it.first == request.source }?.second
        if (frames == null) {
            releaseOpened()
            fresh = true
            frames = try {
                open(request.source)
            } catch (_: Exception) {
                null
            }
            if (frames != null) {
                opened = request.source to frames
                active = frames
                // close() ran while the file was opening and did not see it.
                if (generation != started) cancelActive()
            }
        }
        val bytes = frames?.let {
            // The duration can be known only once the first frame was requested.
            val frame = attempt { it.frameAt(request.positionMs) }
            end = isEndRequest(request.positionMs, it.durationMs)
            frame ?: if (end) attempt { it.lastFrame() } else null
        }
        val detail = try {
            frames?.detail
        } catch (_: Exception) {
            null
        }?.takeIf { it.isNotEmpty() }?.let { " $it" }.orEmpty()
        log("preview ms=${clock() - begin} result=${if (bytes == null) "null" else "frame"} cached=false$detail" +
            " end=$end fresh=$fresh")
        return bytes
    }

    private fun attempt(block: () -> ByteArray?): ByteArray? = try {
        block()
    } catch (_: Exception) {
        null
    }

    private fun releaseOpened() {
        val frames = opened?.second ?: return
        opened = null
        if (active === frames) active = null
        try {
            frames.release()
        } catch (_: Exception) {
        }
    }
}

/**
 * Production wiring: a named preview thread that waits for each frame, replies on main, and a
 * second, paused player for the frames ([PreviewPlayer]). The player and GL run on their own
 * thread, so cancelling never waits for the preview thread.
 */
@UnstableApi
internal class AndroidScrubPreviews(owner: Context) {
    private val appContext = owner.applicationContext
    private val executor = Executors.newSingleThreadExecutor { Thread(it, "WakeTokScrub") }
    private val decoderThread = HandlerThread("WakeTokPreview").apply { start() }
    private val decoderHandler = Handler(decoderThread.looper)
    private val handler = Handler(Looper.getMainLooper())
    private val previews = ScrubPreviews<Uri>(
        { PreviewPlayer(ExoPreviewEngine(appContext, it, decoderHandler)) },
        executor::execute,
        { handler.post(it) },
        SystemClock::elapsedRealtime,
        { Log.i("WakeTokPlayback", it) },
    )

    fun request(source: Uri?, positionMs: Long, reply: (ByteArray?) -> Unit) =
        previews.request(source, positionMs, reply)

    fun close() = previews.close()

    /** The release that dispose() posts is already queued, so quitSafely() still runs it. */
    fun dispose() {
        previews.dispose()
        executor.shutdown()
        decoderThread.quitSafely()
    }
}
