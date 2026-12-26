package com.dennycgan.waketok.playback

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

internal const val PREVIEW_MAX_WIDTH = 160
internal const val PREVIEW_MAX_HEIGHT = 280
private const val PREVIEW_JPEG_QUALITY = 75
private const val END_WINDOW_MS = 1000L
// Each JPEG is under 10 KB, so the cache stays under 1 MB.
internal const val PREVIEW_CACHE_SIZE = 64

/** One open video file for scrub previews. Called on the preview thread only. */
internal interface PreviewFrames {
    val durationMs: Long?
    fun frameAt(positionMs: Long): ByteArray?
    fun lastFrame(): ByteArray?
    fun release()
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
 * Every request is answered exactly once. One open file is reused for the same source and
 * released on [close], after any extraction in progress, whose result is then dropped.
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
    private var generation = 0L
    private var disposed = false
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
            val bytes = extract(request)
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
        worker { releaseOpened() }
    }

    /** Engine teardown. The caller shuts the preview thread down after this. */
    fun dispose() {
        close()
        disposed = true
    }

    private fun extract(request: Request<S>): ByteArray? {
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
            if (frames != null) opened = request.source to frames
        }
        val bytes = frames?.let {
            end = isEndRequest(request.positionMs, it.durationMs)
            attempt { it.frameAt(request.positionMs) } ?: if (end) attempt { it.lastFrame() } else null
        }
        log("preview ms=${clock() - begin} result=${if (bytes == null) "null" else "frame"} cached=false end=$end" +
            " fresh=$fresh")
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
        try {
            frames.release()
        } catch (_: Exception) {
        }
    }
}

/** Production wiring: a named preview thread, replies on main, system frame retrieval. */
internal class AndroidScrubPreviews(owner: Context) {
    private val appContext = owner.applicationContext
    private val executor = Executors.newSingleThreadExecutor { Thread(it, "WakeTokScrub") }
    private val handler = Handler(Looper.getMainLooper())
    private val previews = ScrubPreviews<Uri>(
        { RetrieverFrames(appContext, it) },
        executor::execute,
        { handler.post(it) },
        SystemClock::elapsedRealtime,
        { Log.i("WakeTokPlayback", it) },
    )

    fun request(source: Uri?, positionMs: Long, reply: (ByteArray?) -> Unit) =
        previews.request(source, positionMs, reply)

    fun close() = previews.close()

    fun dispose() {
        previews.dispose()
        executor.shutdown()
    }
}

/** System frame retrieval. The scaled frame is already upright and fitted to the box. */
private class RetrieverFrames(context: Context, uri: Uri) : PreviewFrames {
    private val retriever = MediaMetadataRetriever()

    init {
        try {
            retriever.setDataSource(context, uri)
        } catch (error: Exception) {
            retriever.release()
            throw error
        }
    }

    override val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()

    // OPTION_CLOSEST decodes up to the target, so the frame matches the picture after release.
    override fun frameAt(positionMs: Long) = retriever.getScaledFrameAtTime(positionMs * 1000,
        MediaMetadataRetriever.OPTION_CLOSEST, PREVIEW_MAX_WIDTH, PREVIEW_MAX_HEIGHT)?.jpeg()

    // Full size from the system: scale down to the same box.
    override fun lastFrame(): ByteArray? {
        val count = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT)
            ?.toIntOrNull()?.takeIf { it > 0 } ?: return null
        val full = retriever.getFrameAtIndex(count - 1) ?: return null
        val (width, height) = fitWithin(full.width, full.height)
        if (width == full.width && height == full.height) return full.jpeg()
        val scaled = Bitmap.createScaledBitmap(full, width, height, true)
        if (scaled !== full) full.recycle()
        return scaled.jpeg()
    }

    override fun release() = retriever.release()

    private fun Bitmap.jpeg(): ByteArray {
        val out = ByteArrayOutputStream()
        compress(Bitmap.CompressFormat.JPEG, PREVIEW_JPEG_QUALITY, out)
        recycle()
        return out.toByteArray()
    }
}
