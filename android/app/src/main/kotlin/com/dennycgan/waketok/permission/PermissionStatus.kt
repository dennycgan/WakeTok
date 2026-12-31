package com.dennycgan.waketok.permission

enum class LibraryAccess {
    NOT_DETERMINED,
    AUTHORIZED,
    LIMITED,
    DENIED,
}

data class PermissionSnapshot(
    val sdkInt: Int,
    val readExternalGranted: Boolean,
    val imagesGranted: Boolean,
    val videoGranted: Boolean,
    val visualUserSelectedGranted: Boolean,
    val shouldShowRationale: Boolean,
    val requestCompletedWithoutGrant: Boolean,
)

object PermissionStatus {
    const val READ_EXTERNAL_STORAGE = "android.permission.READ_EXTERNAL_STORAGE"
    const val READ_MEDIA_IMAGES = "android.permission.READ_MEDIA_IMAGES"
    const val READ_MEDIA_VIDEO = "android.permission.READ_MEDIA_VIDEO"
    const val READ_MEDIA_VISUAL_USER_SELECTED =
        "android.permission.READ_MEDIA_VISUAL_USER_SELECTED"

    const val WRITE_EXTERNAL_STORAGE = "android.permission.WRITE_EXTERNAL_STORAGE"
    const val ACCESS_MEDIA_LOCATION = "android.permission.ACCESS_MEDIA_LOCATION"

    fun permissionsToRequest(sdkInt: Int): Array<String> {
        return when {
            sdkInt <= 29 ->
                arrayOf(READ_EXTERNAL_STORAGE, WRITE_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION)
            sdkInt <= 32 -> arrayOf(READ_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION)
            else -> readPermissions(sdkInt)
        }
    }

    /** Only these decide whether the user can browse. */
    fun readPermissions(sdkInt: Int): Array<String> {
        return when {
            sdkInt <= 32 -> arrayOf(READ_EXTERNAL_STORAGE)
            sdkInt == 33 -> arrayOf(READ_MEDIA_IMAGES, READ_MEDIA_VIDEO)
            else ->
                arrayOf(
                    READ_MEDIA_IMAGES,
                    READ_MEDIA_VIDEO,
                    READ_MEDIA_VISUAL_USER_SELECTED,
                )
        }
    }

    fun snapshot(
        sdkInt: Int,
        isGranted: (String) -> Boolean,
        shouldShowRationale: (String) -> Boolean,
        requestCompletedWithoutGrant: Boolean,
    ): PermissionSnapshot {
        val rationale = readPermissions(sdkInt).any(shouldShowRationale)
        return PermissionSnapshot(
            sdkInt = sdkInt,
            readExternalGranted = isGranted(READ_EXTERNAL_STORAGE),
            imagesGranted = isGranted(READ_MEDIA_IMAGES),
            videoGranted = isGranted(READ_MEDIA_VIDEO),
            visualUserSelectedGranted = isGranted(READ_MEDIA_VISUAL_USER_SELECTED),
            shouldShowRationale = rationale,
            requestCompletedWithoutGrant = requestCompletedWithoutGrant,
        )
    }

    /** The permission a move needs besides full access, or null. */
    fun writePermissionForMove(sdkInt: Int): String? =
        if (sdkInt <= 29) WRITE_EXTERNAL_STORAGE else null

    /**
     * Permissions to top up before a move on Android 10. Write gates the move;
     * location is requested with it so geotagged video does not hang on open.
     */
    fun movePermissionsToRequest(sdkInt: Int): Array<String> =
        if (sdkInt <= 29) {
            arrayOf(WRITE_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION)
        } else {
            emptyArray()
        }

    fun missingMovePermissions(sdkInt: Int, isGranted: (String) -> Boolean): Array<String> =
        movePermissionsToRequest(sdkInt).filterNot(isGranted).toTypedArray()

    fun hasWriteForMove(sdkInt: Int, isGranted: (String) -> Boolean): Boolean {
        val needed = writePermissionForMove(sdkInt) ?: return true
        return isGranted(needed)
    }

    fun resolve(snapshot: PermissionSnapshot): LibraryAccess {
        if (snapshot.sdkInt <= 32) {
            if (snapshot.readExternalGranted) {
                return LibraryAccess.AUTHORIZED
            }
        } else {
            if (snapshot.imagesGranted && snapshot.videoGranted) {
                return LibraryAccess.AUTHORIZED
            }
            if (snapshot.imagesGranted || snapshot.videoGranted) {
                return LibraryAccess.LIMITED
            }
            if (snapshot.sdkInt >= 34 && snapshot.visualUserSelectedGranted) {
                return LibraryAccess.LIMITED
            }
        }
        if (snapshot.shouldShowRationale) {
            return LibraryAccess.NOT_DETERMINED
        }
        if (!snapshot.requestCompletedWithoutGrant) {
            return LibraryAccess.NOT_DETERMINED
        }
        return LibraryAccess.DENIED
    }

    fun hasLibraryAccess(access: LibraryAccess): Boolean {
        return access == LibraryAccess.AUTHORIZED || access == LibraryAccess.LIMITED
    }

    fun shouldClearRequestFlag(access: LibraryAccess): Boolean {
        return hasLibraryAccess(access)
    }

    fun shouldWriteRequestFlag(
        grantResultsEmpty: Boolean,
        accessAfterRequest: LibraryAccess,
    ): Boolean {
        if (grantResultsEmpty) {
            return false
        }
        return !hasLibraryAccess(accessAfterRequest)
    }
}
