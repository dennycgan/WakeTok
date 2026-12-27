package com.dennycgan.waketok.host

import android.app.Activity
import android.provider.MediaStore
import android.view.WindowManager
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.generated.AndroidPlaybackFlutterApi
import com.dennycgan.waketok.generated.AndroidVideoSurfaceDto
import com.dennycgan.waketok.generated.PlaybackApi
import com.dennycgan.waketok.generated.PlaybackFlutterApi
import com.dennycgan.waketok.generated.PlaybackIntentDto
import com.dennycgan.waketok.generated.PlaybackItemDto
import com.dennycgan.waketok.generated.PlaybackPlanDto
import com.dennycgan.waketok.generated.PlaybackRuntimeEventDto
import com.dennycgan.waketok.generated.PlaybackState
import com.dennycgan.waketok.generated.PlaybackSurfaceAttachedDto
import com.dennycgan.waketok.generated.ScrubPreviewFrameDto
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.permission.LibraryAccess
import com.dennycgan.waketok.permission.PermissionController
import com.dennycgan.waketok.playback.AndroidPlayback
import com.dennycgan.waketok.playback.AndroidScrubPreviews
import com.dennycgan.waketok.playback.Completion
import com.dennycgan.waketok.playback.Geometry
import com.dennycgan.waketok.playback.Phase
import com.dennycgan.waketok.playback.PlaybackEvents
import com.dennycgan.waketok.playback.Sample
import com.dennycgan.waketok.playback.VideoSource
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.view.TextureRegistry

internal class PlaybackHost(
    private val activity: Activity, messenger: BinaryMessenger, textures: TextureRegistry,
    private val permission: PermissionController, private val library: MediaLibrary,
) : PlaybackApi, PlaybackEvents {
    private val common = PlaybackFlutterApi(messenger)
    private val android = AndroidPlaybackFlutterApi(messenger)
    private val engine = AndroidPlayback(activity, textures, this, ::videoSource)
    private val previews = AndroidScrubPreviews(activity)
    private val session get() = engine.session

    private fun videoSource(raw: String): VideoSource? {
        when (permission.currentAccess()) {
            LibraryAccess.AUTHORIZED, LibraryAccess.LIMITED -> Unit
            else -> throw SecurityException()
        }
        return MediaId.parse(raw)?.takeIf { it.id >= 0 }?.let {
            VideoSource(library.videoUri(it), it.volumeName == MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
    }
    private var plan: PlaybackPlanDto? = null
    private var keepScreenOn = false

    private fun reply(callback: (Result<Unit>) -> Unit): Completion = { failure ->
        callback(if (failure == null) Result.success(Unit)
            else Result.failure(flutterError(failure.wire, "Video playback request failed")))
    }

    override fun load(item: PlaybackItemDto, callback: (Result<Unit>) -> Unit) {
        if (item.assetIdentifier != session.currentAsset) previews.close()
        engine.load(item.assetIdentifier, item.feedIndex, reply(callback))
    }

    override fun play() = session.play(false)
    override fun playFromCurrentPosition() = session.play(true)
    override fun pause() = session.pause()
    override fun seek(positionSeconds: Double, callback: (Result<Unit>) -> Unit) =
        session.seek((positionSeconds * 1000).toLong(), reply(callback))

    override fun setRate(rate: Double) = session.setRate(rate.toFloat())
    override fun setMute(muted: Boolean) = session.mute(muted)
    override fun setTransitionAudioSuppressed(suppressed: Boolean) = session.suppress(suppressed)
    override fun setPlaybackPlan(plan: PlaybackPlanDto) { this.plan = plan }
    override fun syncPlanPosition(assetIdentifier: String, feedIndex: Long) {
        plan = plan?.copy(currentIndex = feedIndex)
        session.position(assetIdentifier, feedIndex)
    }
    override fun setPlaybackIntent(intent: PlaybackIntentDto) =
        session.intent(intent.assetIdentifier, intent.startsNewNavigationActivation, intent.clearsPendingNavigationActivation)

    override fun clearPlaybackPool() {
        plan = null
        session.clear()
        previews.close()
    }
    override fun cancelInFlightPrepare(assetIdentifier: String) {
        session.cancel(assetIdentifier)
        if (session.currentAsset == null) previews.close()
    }
    override fun getPlaybackPoolEpoch() = session.epoch
    override fun notifyDisplaySurfaceReady(assetIdentifier: String) = session.notifySurface(assetIdentifier)
    override fun updateNowPlayingMetadata() = Unit
    override fun setDisplayMagnification(scale: Double, translationX: Double, translationY: Double) = Unit
    // The frame is the one the main player shows after the same exact seek, which can be later
    // than the request (sparse frames) or earlier (last frame). The requested time is reported:
    // Dart drops frames more than 1 s away, which would hide correct frames.
    override fun requestScrubPreviewFrame(positionSeconds: Double, callback: (Result<ScrubPreviewFrameDto?>) -> Unit) {
        if (!positionSeconds.isFinite() || positionSeconds < 0) {
            callback(Result.success(null))
            return
        }
        val source = session.currentAsset?.let {
            try {
                videoSource(it)
            } catch (_: RuntimeException) {
                null
            }
        }
        previews.request(source?.uri, (positionSeconds * 1000).toLong()) { jpeg ->
            callback(Result.success(jpeg?.let { ScrubPreviewFrameDto(it, positionSeconds) }))
        }
    }

    override fun runtime(asset: String?, index: Long, phase: Phase, sample: Sample) {
        val keep = phase == Phase.PLAYING || phase == Phase.WAITING_FOR_MEDIA
        if (keep != keepScreenOn) {
            keepScreenOn = keep
            val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            if (keep) activity.window.addFlags(flag) else activity.window.clearFlags(flag)
        }
        common.onPlaybackRuntimeEvent(PlaybackRuntimeEventDto(plan?.planId.orEmpty(), asset.orEmpty(), index,
            sample.position / 1000.0, PlaybackState.valueOf(phase.name), sample.duration?.div(1000.0))) {}
    }

    override fun surface(asset: String?, geometry: Geometry?) {
        val dto = if (asset != null && geometry != null) {
            AndroidVideoSurfaceDto(asset, geometry.texture, geometry.width.toLong(), geometry.height.toLong(),
                geometry.ratio.toDouble(), geometry.rotation.toLong())
        } else null
        android.onVideoSurfaceChanged(dto) {}
    }

    override fun visible(asset: String, index: Long, epoch: Long) =
        common.onPlaybackSurfaceReadyForDisplay(PlaybackSurfaceAttachedDto(asset, index, epoch)) {}

    override fun systemStop(asset: String) = android.onPlaybackStoppedBySystem(asset) {}
    fun lifecycle(started: Boolean) {
        session.lifecycle(started)
        if (!started) previews.close()
    }
    fun close() {
        previews.dispose()
        engine.close()
    }
}
