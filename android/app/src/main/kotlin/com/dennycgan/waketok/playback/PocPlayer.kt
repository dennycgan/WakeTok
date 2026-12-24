package com.dennycgan.waketok.playback

import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.view.TextureRegistry

@UnstableApi
class PocPlayer(
    context: Context,
    private val engine: FlutterEngine,
    private val libraryUri: (String, Long) -> Uri,
    private val listener: Listener,
) : TextureRegistry.SurfaceProducer.Callback {
    interface Listener {
        fun onFirstFrame(requestId: Long, firstFrameMs: Long)

        fun onPlaybackError(requestId: Long, code: String)

        fun onVideoGeometry(
            requestId: Long,
            width: Int,
            height: Int,
            rotationDegrees: Int,
            pixelWidthHeightRatio: Float,
            applyRotation: Boolean,
        )
    }

    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val useSurfaceTexture = Build.VERSION.SDK_INT < 30

    private var producer: TextureRegistry.SurfaceProducer? = null
    private var textureEntry: TextureRegistry.SurfaceTextureEntry? = null
    private var textureSurface: Surface? = null
    private var currentTextureId = -1L
    private var player: ExoPlayer? = null
    private var attachedSurface: Surface? = null
    private var currentRequestId = 0L
    private var bindStartedElapsedMs = 0L
    private var fileInfoReadyMs = -1L
    private var firstFrameAccepted = false
    private var currentStorage = "internal"
    private var currentIsFirst = true
    private var currentDecoderName = "unknown"
    private var currentSurfaceSwapMs = -1L
    private var attemptSeq = 0
    private val seenKeys = HashSet<String>()

    fun ensureTexture(): Long = currentTextureId

    fun bindAndPlay(requestId: Long, volume: String, mediaId: Long, storage: String): Long {
        var textureId = -1L
        runOnMain {
            stopInternal()
            val exo = ensurePlayer()
            // First-frame timing starts before the surface swap.
            bindStartedElapsedMs = SystemClock.elapsedRealtime()
            currentRequestId = requestId
            fileInfoReadyMs = -1L
            firstFrameAccepted = false
            currentStorage = storage
            currentDecoderName = "unknown"
            currentSurfaceSwapMs = -1L
            val key = "$volume:$mediaId"
            currentIsFirst = seenKeys.add(key)
            attemptSeq += 1
            textureId = replaceTextureAndAttach(exo)
            exo.volume = 1f
            exo.repeatMode = Player.REPEAT_MODE_ONE
            exo.setMediaItem(MediaItem.fromUri(libraryUri(volume, mediaId)))
            exo.prepare()
            exo.play()
        }
        return textureId
    }

    fun stopPlayback() {
        runOnMain { stopInternal() }
    }

    fun release() {
        runOnMain {
            stopInternal()
            player?.release()
            player = null
            attachedSurface = null
            releaseCurrentTexture()
        }
    }

    override fun onSurfaceCleanup() {
        val exo = player ?: return
        exo.setVideoSurface(null)
        attachedSurface = null
    }

    override fun onSurfaceAvailable() {
        val exo = player ?: return
        attachProducerSurface(exo)
    }

    private fun ensurePlayer(): ExoPlayer {
        player?.let {
            return it
        }
        val exo =
            ExoPlayer.Builder(
                appContext,
                DefaultRenderersFactory(appContext).setEnableDecoderFallback(true),
            ).build()
        exo.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build(),
            true,
        )
        exo.addListener(playerListener)
        exo.addAnalyticsListener(analyticsListener)
        player = exo
        return exo
    }

    private fun replaceTextureAndAttach(exo: ExoPlayer): Long {
        val swapStartedMs = SystemClock.elapsedRealtime()
        val oldProducer = producer
        val oldEntry = textureEntry
        val oldSurface = textureSurface
        producer = null
        textureEntry = null
        textureSurface = null
        attachedSurface = null

        val surface: Surface
        val textureId: Long
        if (useSurfaceTexture) {
            val entry = engine.renderer.createSurfaceTexture()
            val created = Surface(entry.surfaceTexture())
            textureEntry = entry
            textureSurface = created
            surface = created
            textureId = entry.id()
        } else {
            val created = engine.renderer.createSurfaceProducer()
            created.setCallback(this)
            producer = created
            surface = created.surface
            textureId = created.id()
        }
        exo.setVideoSurface(surface)
        attachedSurface = surface
        currentTextureId = textureId
        currentSurfaceSwapMs = SystemClock.elapsedRealtime() - swapStartedMs

        oldProducer?.setCallback(null)
        oldProducer?.release()
        oldSurface?.release()
        oldEntry?.release()
        return textureId
    }

    private fun attachProducerSurface(exo: ExoPlayer) {
        val surfaceProducer = producer ?: return
        val surface = surfaceProducer.surface
        if (attachedSurface === surface) {
            return
        }
        exo.setVideoSurface(surface)
        attachedSurface = surface
    }

    private fun releaseCurrentTexture() {
        producer?.setCallback(null)
        producer?.release()
        producer = null
        textureSurface?.release()
        textureSurface = null
        textureEntry?.release()
        textureEntry = null
        currentTextureId = -1L
    }

    private fun stopInternal() {
        val exo = player ?: return
        val openRequest = currentRequestId
        val waitingForFirstFrame = openRequest != 0L && !firstFrameAccepted
        val waitedMs =
            if (bindStartedElapsedMs > 0L) {
                SystemClock.elapsedRealtime() - bindStartedElapsedMs
            } else {
                0L
            }
        exo.volume = 0f
        exo.playWhenReady = false
        val cancelInfo = if (waitingForFirstFrame) trackLogFields() else null
        exo.stop()
        exo.clearMediaItems()
        currentRequestId = 0L
        firstFrameAccepted = false
        if (waitingForFirstFrame && cancelInfo != null) {
            logCancel(openRequest, waitedMs, cancelInfo)
        }
    }

    private val playerListener =
        object : Player.Listener {
            override fun onPlayerError(error: PlaybackException) {
                failCurrent(error.errorCodeName)
            }

            override fun onTracksChanged(tracks: Tracks) {
                if (currentRequestId == 0L) {
                    return
                }
                if (fileInfoReadyMs < 0L && tracks.groups.isNotEmpty()) {
                    fileInfoReadyMs = SystemClock.elapsedRealtime() - bindStartedElapsedMs
                }
                val videoGroups = tracks.groups.filter { it.type == C.TRACK_TYPE_VIDEO }
                if (videoGroups.isEmpty()) {
                    return
                }
                val anySupported =
                    videoGroups.any { group ->
                        (0 until group.length).any { index ->
                            group.isTrackSupported(index, true)
                        }
                    }
                if (!anySupported) {
                    failCurrent("unsupported_video")
                }
            }

            override fun onVideoSizeChanged(videoSize: VideoSize) {
                if (currentRequestId == 0L) {
                    return
                }
                publishGeometry(videoSize)
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                if (currentRequestId == 0L) {
                    return
                }
                if (playbackState == Player.STATE_READY &&
                    player?.currentTracks?.groups?.none { it.type == C.TRACK_TYPE_VIDEO } == true
                ) {
                    failCurrent("unsupported_video")
                }
            }
        }

    private val analyticsListener =
        object : AnalyticsListener {
            override fun onVideoDecoderInitialized(
                eventTime: AnalyticsListener.EventTime,
                decoderName: String,
                initializedTimestampMs: Long,
                initializationDurationMs: Long,
            ) {
                if (currentRequestId == 0L) {
                    return
                }
                currentDecoderName = decoderName
            }

            override fun onRenderedFirstFrame(
                eventTime: AnalyticsListener.EventTime,
                output: Any,
                renderTimeMs: Long,
            ) {
                val requestId = currentRequestId
                if (requestId == 0L || firstFrameAccepted) {
                    return
                }
                if (renderTimeMs < bindStartedElapsedMs) {
                    return
                }
                firstFrameAccepted = true
                val firstFrameMs = renderTimeMs - bindStartedElapsedMs
                logAttempt(requestId, firstFrameMs, "success", "")
                listener.onFirstFrame(requestId, firstFrameMs)
            }
        }

    private fun publishGeometry(videoSize: VideoSize) {
        val width = videoSize.width
        val height = videoSize.height
        if (width <= 0 || height <= 0) {
            return
        }
        val format = player?.videoFormat
        val rotation = format?.rotationDegrees ?: 0
        val par =
            if (videoSize.pixelWidthHeightRatio > 0f) {
                videoSize.pixelWidthHeightRatio
            } else {
                1f
            }
        val applyRotation =
            if (useSurfaceTexture) {
                false
            } else {
                producer?.handlesCropAndRotation() != true
            }
        listener.onVideoGeometry(
            currentRequestId,
            width,
            height,
            rotation,
            par,
            applyRotation,
        )
    }

    private fun failCurrent(code: String) {
        val requestId = currentRequestId
        if (requestId == 0L) {
            return
        }
        if (firstFrameAccepted) {
            Log.i(
                TAG,
                "seq=$attemptSeq storage=$currentStorage result=success " +
                    "afterSuccessError code=$code request=$requestId",
            )
            listener.onPlaybackError(requestId, code)
            return
        }
        firstFrameAccepted = true
        logAttempt(requestId, -1L, "error", code)
        listener.onPlaybackError(requestId, code)
        stopInternal()
    }

    private fun logAttempt(
        requestId: Long,
        firstFrameMs: Long,
        result: String,
        code: String,
    ) {
        val info = trackLogFields()
        val visit = if (currentIsFirst) "first" else "repeat"
        Log.i(
            TAG,
            "seq=$attemptSeq storage=$currentStorage visit=$visit " +
                "res=${info.resolution} rot=${info.rotation} codec=${info.codec} " +
                "fps=${info.frameRate} trackSupport=${info.trackSupport} " +
                "decoder=$currentDecoderName surfaceSwapMs=$currentSurfaceSwapMs " +
                "fileInfoMs=$fileInfoReadyMs firstFrameMs=$firstFrameMs " +
                "result=$result code=$code request=$requestId",
        )
    }

    fun logCancel(
        requestId: Long,
        waitedMs: Long,
        info: TrackLogFields = trackLogFields(),
    ) {
        if (requestId == 0L) {
            return
        }
        val visit = if (currentIsFirst) "first" else "repeat"
        Log.i(
            TAG,
            "seq=$attemptSeq storage=$currentStorage visit=$visit " +
                "res=${info.resolution} rot=${info.rotation} codec=${info.codec} " +
                "fps=${info.frameRate} trackSupport=${info.trackSupport} " +
                "decoder=$currentDecoderName surfaceSwapMs=$currentSurfaceSwapMs " +
                "fileInfoMs=$fileInfoReadyMs " +
                "firstFrameMs=-1 result=cancel waitedMs=$waitedMs code= request=$requestId",
        )
    }

    private fun trackLogFields(): TrackLogFields {
        val track = selectedVideoTrack()
        val format = track?.format ?: player?.videoFormat
        val resolution =
            if (format != null && format.width > 0 && format.height > 0) {
                "${format.width}x${format.height}"
            } else {
                "unknown"
            }
        val rotation = format?.rotationDegrees ?: -1
        val codec = format?.sampleMimeType ?: "unknown"
        val frameRate =
            if (format != null && format.frameRate > 0f) {
                format.frameRate.toString()
            } else {
                "unknown"
            }
        val trackSupport = track?.support?.toString() ?: "unknown"
        return TrackLogFields(resolution, rotation, codec, frameRate, trackSupport)
    }

    private fun selectedVideoTrack(): VideoTrackInfo? {
        val tracks = player?.currentTracks ?: return null
        var fallback: VideoTrackInfo? = null
        for (group in tracks.groups) {
            if (group.type != C.TRACK_TYPE_VIDEO) {
                continue
            }
            for (index in 0 until group.length) {
                val info =
                    VideoTrackInfo(
                        format = group.getTrackFormat(index),
                        support = group.getTrackSupport(index),
                    )
                if (group.isTrackSelected(index)) {
                    return info
                }
                if (fallback == null) {
                    fallback = info
                }
            }
        }
        return fallback
    }

    private data class VideoTrackInfo(
        val format: Format,
        val support: Int,
    )

    data class TrackLogFields(
        val resolution: String,
        val rotation: Int,
        val codec: String,
        val frameRate: String,
        val trackSupport: String,
    )

    private fun runOnMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post(block)
        }
    }

    companion object {
        private const val TAG = "PocA1"
    }
}
