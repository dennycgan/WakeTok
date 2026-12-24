package com.dennycgan.waketok.host

import android.app.Activity
import android.content.pm.PackageManager
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import com.dennycgan.waketok.generated.AndroidPocA1Api
import com.dennycgan.waketok.generated.AndroidPocA1FlutterApi
import com.dennycgan.waketok.generated.PocMediaItemDto
import com.dennycgan.waketok.generated.PocStorageCountsDto
import com.dennycgan.waketok.image.ThumbnailLoader
import com.dennycgan.waketok.library.MediaStoreLibrary
import com.dennycgan.waketok.permission.StoragePermission
import com.dennycgan.waketok.playback.PocPlayer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class PocA1Host(
    private val activity: Activity,
    engine: FlutterEngine,
) : AndroidPocA1Api, PocPlayer.Listener {
    private val messenger: BinaryMessenger = engine.dartExecutor.binaryMessenger
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newFixedThreadPool(2)
    private val permission = StoragePermission(activity)
    private val library = MediaStoreLibrary(activity.applicationContext)
    private val thumbnails = ThumbnailLoader(activity.applicationContext)
    private val flutterApi = AndroidPocA1FlutterApi(messenger)
    private val thumbnailSignals = ConcurrentHashMap<String, CancellationSignal>()
    private val cancelledThumbnails = ConcurrentHashMap.newKeySet<String>()
    private val player =
        PocPlayer(
            context = activity.applicationContext,
            engine = engine,
            libraryUri = { volume, mediaId -> library.contentUri(volume, mediaId, isVideo = true) },
            listener = this,
        )

    override fun hasReadPermission(): Boolean = permission.hasReadPermission()

    override fun requestReadPermission(callback: (Result<Boolean>) -> Unit) {
        if (permission.hasReadPermission()) {
            callback(Result.success(true))
            return
        }
        pendingPermission = callback
        permission.requestReadPermission()
    }

    override fun queryCounts(callback: (Result<PocStorageCountsDto>) -> Unit) {
        executor.execute {
            try {
                val counts = library.queryCounts()
                mainHandler.post {
                    callback(
                        Result.success(
                            PocStorageCountsDto(
                                internalPhotos = counts.internalPhotos.toLong(),
                                internalVideos = counts.internalVideos.toLong(),
                                sdPhotos = counts.sdPhotos.toLong(),
                                sdVideos = counts.sdVideos.toLong(),
                                hasSdCard = counts.hasSdCard,
                            ),
                        ),
                    )
                }
            } catch (error: Exception) {
                mainHandler.post { callback(Result.failure(error)) }
            }
        }
    }

    override fun listMedia(storage: String, callback: (Result<List<PocMediaItemDto>>) -> Unit) {
        executor.execute {
            try {
                val items =
                    library.listMedia(storage).map { item ->
                        PocMediaItemDto(
                            volume = item.volume,
                            mediaId = item.mediaId,
                            isVideo = item.isVideo,
                        )
                    }
                mainHandler.post { callback(Result.success(items)) }
            } catch (error: Exception) {
                mainHandler.post { callback(Result.failure(error)) }
            }
        }
    }

    override fun loadThumbnail(
        volume: String,
        mediaId: Long,
        isVideo: Boolean,
        callback: (Result<ByteArray?>) -> Unit,
    ) {
        val key = thumbnailKey(volume, mediaId, isVideo)
        val signal = CancellationSignal()
        cancelledThumbnails.remove(key)
        thumbnailSignals[key] = signal
        executor.execute {
            val bytes =
                try {
                    if (signal.isCanceled || cancelledThumbnails.contains(key)) {
                        null
                    } else {
                        thumbnails.loadJpeg(
                            library.contentUri(volume, mediaId, isVideo),
                            signal,
                        )
                    }
                } catch (_: Exception) {
                    null
                }
            thumbnailSignals.remove(key, signal)
            cancelledThumbnails.remove(key)
            mainHandler.post { callback(Result.success(bytes)) }
        }
    }

    override fun cancelThumbnail(volume: String, mediaId: Long, isVideo: Boolean) {
        val key = thumbnailKey(volume, mediaId, isVideo)
        cancelledThumbnails.add(key)
        thumbnailSignals[key]?.cancel()
    }

    override fun ensureTexture(): Long = player.ensureTexture()

    override fun bindAndPlay(
        requestId: Long,
        volume: String,
        mediaId: Long,
        storage: String,
    ): Long {
        return player.bindAndPlay(requestId, volume, mediaId, storage)
    }

    override fun stopPlayback() {
        player.stopPlayback()
    }

    fun dispose() {
        thumbnailSignals.values.forEach { it.cancel() }
        thumbnailSignals.clear()
        cancelledThumbnails.clear()
        player.release()
        executor.shutdownNow()
        AndroidPocA1Api.setUp(messenger, null)
    }

    override fun onFirstFrame(requestId: Long, firstFrameMs: Long) {
        flutterApi.onFirstFrame(requestId, firstFrameMs) {}
    }

    override fun onPlaybackError(requestId: Long, code: String) {
        flutterApi.onPlaybackError(requestId, code) {}
    }

    override fun onVideoGeometry(
        requestId: Long,
        width: Int,
        height: Int,
        rotationDegrees: Int,
        pixelWidthHeightRatio: Float,
        applyRotation: Boolean,
    ) {
        flutterApi.onVideoGeometry(
            requestId,
            width.toLong(),
            height.toLong(),
            rotationDegrees.toLong(),
            pixelWidthHeightRatio.toDouble(),
            applyRotation,
        ) {}
    }

    private fun thumbnailKey(volume: String, mediaId: Long, isVideo: Boolean): String {
        return "$volume:$mediaId:$isVideo"
    }

    companion object {
        @Volatile private var instance: PocA1Host? = null
        private var pendingPermission: ((Result<Boolean>) -> Unit)? = null

        fun attach(activity: Activity, engine: FlutterEngine): PocA1Host {
            instance?.dispose()
            val host = PocA1Host(activity, engine)
            instance = host
            AndroidPocA1Api.setUp(engine.dartExecutor.binaryMessenger, host)
            return host
        }

        fun release(host: PocA1Host) {
            if (instance !== host) {
                return
            }
            host.dispose()
            instance = null
            pendingPermission = null
        }

        fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
            if (requestCode != StoragePermission.REQUEST_CODE) {
                return false
            }
            val granted =
                grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermission?.invoke(Result.success(granted))
            pendingPermission = null
            return true
        }
    }
}
