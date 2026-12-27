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

    fun permissionsToRequest(sdkInt: Int): Array<String> {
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
