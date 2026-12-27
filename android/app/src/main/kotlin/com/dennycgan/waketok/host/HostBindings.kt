package com.dennycgan.waketok.host

import android.app.Activity
import android.os.Build
import com.dennycgan.waketok.generated.AndroidPlatformApi
import com.dennycgan.waketok.generated.PhotoLibraryApi
import com.dennycgan.waketok.generated.PlaybackApi
import com.dennycgan.waketok.image.DisplayImages
import com.dennycgan.waketok.image.PixelSize
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.permission.PermissionController
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.view.TextureRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

class HostBindings private constructor(
    val permission: PermissionController,
    private val scope: CoroutineScope,
    private val photoHost: PhotoLibraryHost,
    private val playbackHost: PlaybackHost,
) {
    fun playbackLifecycle(started: Boolean) = playbackHost.lifecycle(started)

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        return permission.onRequestPermissionsResult(requestCode, grantResults)
    }

    fun unregister(messenger: BinaryMessenger) {
        playbackHost.close()
        PlaybackApi.setUp(messenger, null)
        permission.cancelPending()
        photoHost.cancelAssetRequests()
        scope.cancel()
        PhotoLibraryApi.setUp(messenger, null)
        AndroidPlatformApi.setUp(messenger, null)
    }

    companion object {
        fun register(activity: Activity, messenger: BinaryMessenger, textures: TextureRegistry): HostBindings {
            val permission = PermissionController(activity)
            val library = MediaLibrary(activity)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
            val images = DisplayImages(activity, scope)
            val photoHost = PhotoLibraryHost(permission, library, scope, images) {
                // Use the active display resolution, including system bars and cutouts.
                val display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    activity.display
                } else {
                    @Suppress("DEPRECATION")
                    activity.windowManager.defaultDisplay
                }
                val mode = display.mode
                val shortEdge = minOf(mode.physicalWidth, mode.physicalHeight)
                val longEdge = maxOf(mode.physicalWidth, mode.physicalHeight)
                PixelSize(shortEdge.coerceAtLeast(1), longEdge.coerceAtLeast(1))
            }
            PhotoLibraryApi.setUp(messenger, photoHost)
            AndroidPlatformApi.setUp(messenger, AndroidPlatformHost(permission))
            val playback = PlaybackHost(activity, messenger, textures, permission, library)
            PlaybackApi.setUp(messenger, playback)
            return HostBindings(permission, scope, photoHost, playback)
        }
    }
}
