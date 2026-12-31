package com.dennycgan.waketok.permission

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings

class PermissionController(private val activity: Activity) {
    private val preferences: SharedPreferences =
        activity.getSharedPreferences(PREFERENCES_NAME, Activity.MODE_PRIVATE)
    private val pendingRequests = mutableListOf<(LibraryAccess) -> Unit>()
    private val pendingLimitedPickers = mutableListOf<() -> Unit>()
    private var requestInFlight = false
    private var pendingWrite: ((Boolean) -> Unit)? = null
    private var settingsOpened = false

    fun currentAccess(): LibraryAccess {
        val access = PermissionStatus.resolve(snapshot())
        if (PermissionStatus.shouldClearRequestFlag(access)) {
            clearRequestFlag()
        }
        return access
    }

    fun hasLibraryAccess(): Boolean = PermissionStatus.hasLibraryAccess(currentAccess())

    fun requestAuthorization(callback: (LibraryAccess) -> Unit) {
        val access = currentAccess()
        if (access == LibraryAccess.AUTHORIZED) {
            callback(access)
            return
        }
        pendingRequests += callback
        startPermissionRequestIfNeeded()
    }

    fun presentLimitedLibraryPicker(callback: () -> Unit) {
        val access = currentAccess()
        val sdkInt = Build.VERSION.SDK_INT
        if (sdkInt >= 34 && access == LibraryAccess.LIMITED) {
            pendingLimitedPickers += callback
            startPermissionRequestIfNeeded()
            return
        }
        if (sdkInt == 33 && access == LibraryAccess.LIMITED) {
            openAppSettings()
        }
        callback()
    }

    fun openAppSettings() {
        val intent =
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", activity.packageName, null)
            }
        activity.startActivity(intent)
        settingsOpened = true
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode == WRITE_REQUEST_CODE) {
            val waiting = pendingWrite
            pendingWrite = null
            waiting?.invoke(hasWriteForMove(activity))
            return true
        }
        if (requestCode != REQUEST_CODE) {
            return false
        }
        requestInFlight = false
        val grantResultsEmpty = grantResults.isEmpty()
        val access = PermissionStatus.resolve(snapshot())
        if (PermissionStatus.shouldClearRequestFlag(access)) {
            clearRequestFlag()
        } else if (PermissionStatus.shouldWriteRequestFlag(grantResultsEmpty, access)) {
            writeRequestFlag()
        }
        val resolved = currentAccess()
        val requests = pendingRequests.toList()
        pendingRequests.clear()
        requests.forEach { it(resolved) }
        val pickers = pendingLimitedPickers.toList()
        pendingLimitedPickers.clear()
        pickers.forEach { it() }
        return true
    }

    fun cancelPending() {
        requestInFlight = false
        pendingWrite = null
        val access = currentAccess()
        val requests = pendingRequests.toList()
        pendingRequests.clear()
        requests.forEach { it(access) }
        val pickers = pendingLimitedPickers.toList()
        pendingLimitedPickers.clear()
        pickers.forEach { it() }
    }

    private fun startPermissionRequestIfNeeded() {
        if (requestInFlight) {
            return
        }
        requestInFlight = true
        activity.requestPermissions(
            PermissionStatus.permissionsToRequest(Build.VERSION.SDK_INT),
            REQUEST_CODE,
        )
    }

    /**
     * On Android 10, asks once for any missing write or media-location permission.
     * The callback is true when write is granted; missing location does not fail it.
     */
    fun requestWriteForMove(callback: (Boolean) -> Unit) {
        val missing =
            PermissionStatus.missingMovePermissions(Build.VERSION.SDK_INT, ::isGranted)
        if (missing.isEmpty()) {
            callback(hasWriteForMove(activity))
            return
        }
        if (pendingWrite != null) {
            callback(false)
            return
        }
        pendingWrite = callback
        try {
            activity.requestPermissions(missing, WRITE_REQUEST_CODE)
        } catch (_: RuntimeException) {
            pendingWrite = null
            callback(false)
        }
    }

    /** True once after the settings page was opened from here. */
    fun consumeSettingsReturn(): Boolean {
        val opened = settingsOpened
        settingsOpened = false
        return opened
    }

    private fun snapshot(): PermissionSnapshot {
        return PermissionStatus.snapshot(
            sdkInt = Build.VERSION.SDK_INT,
            isGranted = ::isGranted,
            shouldShowRationale = activity::shouldShowRequestPermissionRationale,
            requestCompletedWithoutGrant = preferences.getBoolean(FLAG_KEY, false),
        )
    }

    private fun isGranted(permission: String): Boolean {
        return activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
    }

    private fun writeRequestFlag() {
        preferences.edit().putBoolean(FLAG_KEY, true).apply()
    }

    private fun clearRequestFlag() {
        if (preferences.contains(FLAG_KEY)) {
            preferences.edit().remove(FLAG_KEY).apply()
        }
    }

    companion object {
        const val REQUEST_CODE = 4202
        const val WRITE_REQUEST_CODE = 4203

        /** Needs no activity, so background work can use it with the application context. */
        fun hasFullAccess(context: Context): Boolean {
            val snapshot =
                PermissionStatus.snapshot(
                    sdkInt = Build.VERSION.SDK_INT,
                    isGranted = { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED },
                    shouldShowRationale = { false },
                    requestCompletedWithoutGrant = false,
                )
            return PermissionStatus.resolve(snapshot) == LibraryAccess.AUTHORIZED
        }

        fun hasWriteForMove(context: Context): Boolean =
            PermissionStatus.hasWriteForMove(Build.VERSION.SDK_INT) {
                context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
            }
        private const val PREFERENCES_NAME = "waketok_permission_request"
        private const val FLAG_KEY = "request_completed_without_grant"
    }
}
