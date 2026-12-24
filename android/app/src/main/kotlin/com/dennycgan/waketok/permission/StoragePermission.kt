package com.dennycgan.waketok.permission

import android.app.Activity
import android.content.pm.PackageManager
import android.Manifest

class StoragePermission(private val activity: Activity) {
    fun hasReadPermission(): Boolean {
        return activity.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED
    }

    fun requestReadPermission() {
        activity.requestPermissions(
            arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
            REQUEST_CODE,
        )
    }

    companion object {
        const val REQUEST_CODE = 4101
    }
}
