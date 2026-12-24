package com.dennycgan.waketok.host

import android.app.Activity
import com.dennycgan.waketok.generated.AndroidPlatformApi
import com.dennycgan.waketok.generated.PhotoLibraryApi
import com.dennycgan.waketok.library.MediaLibrary
import com.dennycgan.waketok.permission.PermissionController
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel

class HostBindings private constructor(
    val permission: PermissionController,
    private val scope: CoroutineScope,
) {
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        return permission.onRequestPermissionsResult(requestCode, grantResults)
    }

    fun unregister(messenger: BinaryMessenger) {
        permission.cancelPending()
        scope.cancel()
        PhotoLibraryApi.setUp(messenger, null)
        AndroidPlatformApi.setUp(messenger, null)
    }

    companion object {
        fun register(activity: Activity, messenger: BinaryMessenger): HostBindings {
            val permission = PermissionController(activity)
            val library = MediaLibrary(activity)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
            PhotoLibraryApi.setUp(messenger, PhotoLibraryHost(permission, library, scope))
            AndroidPlatformApi.setUp(messenger, AndroidPlatformHost(permission))
            return HostBindings(permission, scope)
        }
    }
}
