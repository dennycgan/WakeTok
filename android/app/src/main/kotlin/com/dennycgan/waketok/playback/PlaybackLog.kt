package com.dennycgan.waketok.playback

import android.os.SystemClock
import android.util.Log

private val VIDEO_TYPES = setOf("video/avc", "video/hevc", "video/mp4v-es", "video/3gpp",
    "video/av01", "video/x-vnd.on2.vp8", "video/x-vnd.on2.vp9", "video/mpeg2",
    "video/mpeg", "video/dolby-vision", "video/x-vc1", "video/wvc1", "video/mjpeg")

internal fun knownVideoCodec(mime: String?): String? = mime?.takeIf { it in VIDEO_TYPES }

// One record per prepare. Record the longest individual UI-thread turn, never worker wait time.
internal class PlaybackLog(val ticket: Long, private val storage: String, val start: Long) {
    var readyMs: Long? = null
    var firstMs: Long? = null
    var geometry: Geometry? = null
    var codec = "unknown"
    var decoder = "unknown"
    var maxMainNs = 0L

    fun elapsed(time: Long = SystemClock.elapsedRealtime()) = (time - start).coerceAtLeast(0)

    fun finish(failure: PlaybackFailure?) {
        val g = geometry
        Log.i("WakeTokPlayback", "seq=$ticket storage=$storage size=${g?.width}x${g?.height}" +
            " rotation=${g?.rotation} codec=$codec decoder=$decoder firstMs=$firstMs readyMs=$readyMs" +
            " mainMs=${maxMainNs / 1_000_000.0} result=${if (failure == null) "ready" else "failed"}" +
            " error=${failure?.wire ?: "none"}")
    }
}
