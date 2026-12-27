package com.dennycgan.waketok.host

import com.dennycgan.waketok.generated.AndroidPlatformApi
import com.dennycgan.waketok.permission.PermissionController

class AndroidPlatformHost(
    private val permission: PermissionController,
) : AndroidPlatformApi {
    override fun openAppSettings() {
        permission.openAppSettings()
    }
}
