package com.dennycgan.waketok.permission

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PermissionStatusTest {
    @Test
    fun requestListFollowsApiLevel() {
        assertArrayEquals(
            arrayOf(
                PermissionStatus.READ_EXTERNAL_STORAGE,
                PermissionStatus.WRITE_EXTERNAL_STORAGE,
                PermissionStatus.ACCESS_MEDIA_LOCATION,
            ),
            PermissionStatus.permissionsToRequest(29),
        )
        assertArrayEquals(
            arrayOf(PermissionStatus.READ_EXTERNAL_STORAGE, PermissionStatus.ACCESS_MEDIA_LOCATION),
            PermissionStatus.permissionsToRequest(30),
        )
        assertArrayEquals(
            arrayOf(PermissionStatus.READ_MEDIA_IMAGES, PermissionStatus.READ_MEDIA_VIDEO),
            PermissionStatus.permissionsToRequest(33),
        )
        assertArrayEquals(
            arrayOf(
                PermissionStatus.READ_MEDIA_IMAGES,
                PermissionStatus.READ_MEDIA_VIDEO,
                PermissionStatus.READ_MEDIA_VISUAL_USER_SELECTED,
            ),
            PermissionStatus.permissionsToRequest(34),
        )
    }

    @Test
    fun api29And30GrantReadAsAuthorized() {
        for (sdk in listOf(29, 30)) {
            assertEquals(
                LibraryAccess.AUTHORIZED,
                PermissionStatus.resolve(legacy(sdk, granted = true)),
            )
        }
    }

    @Test
    fun api33And34GrantBothMediaTypesAsAuthorized() {
        for (sdk in listOf(33, 34)) {
            assertEquals(
                LibraryAccess.AUTHORIZED,
                PermissionStatus.resolve(
                    modern(sdk, images = true, video = true, selected = false),
                ),
            )
        }
    }

    @Test
    fun api33And34PartialMediaGrantIsLimited() {
        for (sdk in listOf(33, 34)) {
            assertEquals(
                LibraryAccess.LIMITED,
                PermissionStatus.resolve(
                    modern(sdk, images = true, video = false, selected = false),
                ),
            )
            assertEquals(
                LibraryAccess.LIMITED,
                PermissionStatus.resolve(
                    modern(sdk, images = false, video = true, selected = false),
                ),
            )
        }
    }

    @Test
    fun api34UserSelectedOnlyIsLimited() {
        assertEquals(
            LibraryAccess.LIMITED,
            PermissionStatus.resolve(
                modern(34, images = false, video = false, selected = true),
            ),
        )
        assertEquals(
            LibraryAccess.NOT_DETERMINED,
            PermissionStatus.resolve(
                modern(33, images = false, video = false, selected = true),
            ),
        )
    }

    @Test
    fun rationaleKeepsNotDeterminedOnEverySupportedApi() {
        for (sdk in listOf(29, 30, 33, 34)) {
            assertEquals(
                LibraryAccess.NOT_DETERMINED,
                PermissionStatus.resolve(deniedLooking(sdk, rationale = true, flag = true)),
            )
        }
    }

    @Test
    fun missingFlagKeepsNotDeterminedOnEverySupportedApi() {
        for (sdk in listOf(29, 30, 33, 34)) {
            assertEquals(
                LibraryAccess.NOT_DETERMINED,
                PermissionStatus.resolve(deniedLooking(sdk, rationale = false, flag = false)),
            )
        }
    }

    @Test
    fun flagWithoutRationaleIsDeniedOnEverySupportedApi() {
        for (sdk in listOf(29, 30, 33, 34)) {
            assertEquals(
                LibraryAccess.DENIED,
                PermissionStatus.resolve(deniedLooking(sdk, rationale = false, flag = true)),
            )
        }
    }

    @Test
    fun flagIsWrittenOnlyWhenAFinishedRequestStillHasNoAccess() {
        assertTrue(
            PermissionStatus.shouldWriteRequestFlag(
                grantResultsEmpty = false,
                accessAfterRequest = LibraryAccess.DENIED,
            ),
        )
        assertTrue(
            PermissionStatus.shouldWriteRequestFlag(
                grantResultsEmpty = false,
                accessAfterRequest = LibraryAccess.NOT_DETERMINED,
            ),
        )
        assertFalse(
            PermissionStatus.shouldWriteRequestFlag(
                grantResultsEmpty = true,
                accessAfterRequest = LibraryAccess.DENIED,
            ),
        )
        assertFalse(
            PermissionStatus.shouldWriteRequestFlag(
                grantResultsEmpty = false,
                accessAfterRequest = LibraryAccess.AUTHORIZED,
            ),
        )
        assertFalse(
            PermissionStatus.shouldWriteRequestFlag(
                grantResultsEmpty = false,
                accessAfterRequest = LibraryAccess.LIMITED,
            ),
        )
    }

    @Test
    fun authorizedOrLimitedClearsTheFlag() {
        assertTrue(PermissionStatus.shouldClearRequestFlag(LibraryAccess.AUTHORIZED))
        assertTrue(PermissionStatus.shouldClearRequestFlag(LibraryAccess.LIMITED))
        assertFalse(PermissionStatus.shouldClearRequestFlag(LibraryAccess.NOT_DETERMINED))
        assertFalse(PermissionStatus.shouldClearRequestFlag(LibraryAccess.DENIED))
    }

    private fun legacy(sdk: Int, granted: Boolean) =
        PermissionSnapshot(
            sdkInt = sdk,
            readExternalGranted = granted,
            imagesGranted = false,
            videoGranted = false,
            visualUserSelectedGranted = false,
            shouldShowRationale = false,
            requestCompletedWithoutGrant = false,
        )

    private fun modern(
        sdk: Int,
        images: Boolean,
        video: Boolean,
        selected: Boolean,
    ) = PermissionSnapshot(
        sdkInt = sdk,
        readExternalGranted = false,
        imagesGranted = images,
        videoGranted = video,
        visualUserSelectedGranted = selected,
        shouldShowRationale = false,
        requestCompletedWithoutGrant = false,
    )

    private fun deniedLooking(sdk: Int, rationale: Boolean, flag: Boolean) =
        PermissionSnapshot(
            sdkInt = sdk,
            readExternalGranted = false,
            imagesGranted = false,
            videoGranted = false,
            visualUserSelectedGranted = false,
            shouldShowRationale = rationale,
            requestCompletedWithoutGrant = flag,
        )
}
