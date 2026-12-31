package com.dennycgan.waketok.permission

import com.dennycgan.waketok.permission.PermissionStatus.ACCESS_MEDIA_LOCATION
import com.dennycgan.waketok.permission.PermissionStatus.READ_EXTERNAL_STORAGE
import com.dennycgan.waketok.permission.PermissionStatus.WRITE_EXTERNAL_STORAGE
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MovePermissionTest {
    private fun access(sdk: Int, granted: Set<String>, rationale: Set<String> = emptySet()) =
        PermissionStatus.resolve(
            PermissionStatus.snapshot(sdk, { it in granted }, { it in rationale }, requestCompletedWithoutGrant = true),
        )

    @Test
    fun requestLists() {
        assertEquals(
            listOf(READ_EXTERNAL_STORAGE, WRITE_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION),
            PermissionStatus.permissionsToRequest(29).toList(),
        )
        for (sdk in 30..32) {
            assertEquals(listOf(READ_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION), PermissionStatus.permissionsToRequest(sdk).toList())
        }
        for (sdk in 33..36) {
            assertEquals(PermissionStatus.readPermissions(sdk).toList(), PermissionStatus.permissionsToRequest(sdk).toList())
        }
    }

    @Test
    fun browsingNeedsOnlyRead() {
        for (sdk in 29..32) {
            assertEquals(LibraryAccess.AUTHORIZED, access(sdk, setOf(READ_EXTERNAL_STORAGE)))
            assertEquals(LibraryAccess.DENIED, access(sdk, setOf(WRITE_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION)))
        }
    }

    @Test
    fun rationaleOfOtherPermissionsIsIgnored() {
        for (sdk in 29..32) {
            assertEquals(LibraryAccess.DENIED, access(sdk, emptySet(), setOf(WRITE_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION)))
            assertEquals(LibraryAccess.NOT_DETERMINED, access(sdk, emptySet(), setOf(READ_EXTERNAL_STORAGE)))
        }
    }

    @Test
    fun onlyAndroid10NeedsWriteForAMove() {
        assertEquals(WRITE_EXTERNAL_STORAGE, PermissionStatus.writePermissionForMove(29))
        for (sdk in 30..36) assertNull(PermissionStatus.writePermissionForMove(sdk))
    }

    @Test
    fun android10MoveRequestsWriteAndLocation() {
        assertEquals(
            listOf(WRITE_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION),
            PermissionStatus.movePermissionsToRequest(29).toList(),
        )
        for (sdk in 30..36) {
            assertEquals(emptyList<String>(), PermissionStatus.movePermissionsToRequest(sdk).toList())
        }
    }

    @Test
    fun missingMovePermissionsWhenBothAbsent() {
        assertEquals(
            listOf(WRITE_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION),
            PermissionStatus.missingMovePermissions(29) { false }.toList(),
        )
    }

    @Test
    fun missingMovePermissionsWhenOnlyLocationAbsent() {
        assertEquals(
            listOf(ACCESS_MEDIA_LOCATION),
            PermissionStatus.missingMovePermissions(29) { it == WRITE_EXTERNAL_STORAGE }.toList(),
        )
    }

    @Test
    fun missingMovePermissionsWhenOnlyWriteAbsent() {
        assertEquals(
            listOf(WRITE_EXTERNAL_STORAGE),
            PermissionStatus.missingMovePermissions(29) { it == ACCESS_MEDIA_LOCATION }.toList(),
        )
    }

    @Test
    fun missingMovePermissionsWhenBothGranted() {
        assertEquals(
            emptyList<String>(),
            PermissionStatus.missingMovePermissions(29) {
                it == WRITE_EXTERNAL_STORAGE || it == ACCESS_MEDIA_LOCATION
            }.toList(),
        )
    }

    @Test
    fun moveAllowedWithoutLocationWhenWriteGranted() {
        assertTrue(
            PermissionStatus.hasWriteForMove(29) { it == WRITE_EXTERNAL_STORAGE || it == READ_EXTERNAL_STORAGE },
        )
        assertFalse(PermissionStatus.hasWriteForMove(29) { it == ACCESS_MEDIA_LOCATION })
        assertFalse(PermissionStatus.hasWriteForMove(29) { false })
        assertTrue(PermissionStatus.hasWriteForMove(30) { false })
    }
}
