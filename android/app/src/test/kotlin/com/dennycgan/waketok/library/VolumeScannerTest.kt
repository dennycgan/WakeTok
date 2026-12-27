package com.dennycgan.waketok.library

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.fail
import org.junit.Test

class VolumeScannerTest {
    @Test
    fun skipsRemovableVolumeThatThrowsAndDisappearsAndIncrementsCounter() {
        val mounted = linkedSetOf(PRIMARY_VOLUME_NAME, "sd-1")
        val loggedCounts = mutableListOf<Long>()
        val scanner =
            VolumeScanner(
                readVolumes = { mounted.toSet() },
                onVolumeLost = { loggedCounts += it },
            )

        val result =
            scanner.scanVolumes(listOf(PRIMARY_VOLUME_NAME, "sd-1")) { volume ->
                if (volume == "sd-1") {
                    mounted.remove("sd-1")
                    throw IllegalArgumentException("Volume gone")
                }
                listOf("primary-item")
            }

        assertEquals(listOf(PRIMARY_VOLUME_NAME), result.survivingVolumes)
        assertEquals(mapOf(PRIMARY_VOLUME_NAME to listOf("primary-item")), result.perVolume)
        assertEquals(1L, scanner.lostCount())
        assertEquals(listOf(1L), loggedCounts)
    }

    @Test
    fun skipsRemovableVolumeWithNullCursorWhenDisappeared() {
        val mounted = linkedSetOf(PRIMARY_VOLUME_NAME, "sd-1")
        val scanner = VolumeScanner(readVolumes = { mounted.toSet() })

        val result =
            scanner.scanVolumes(listOf(PRIMARY_VOLUME_NAME, "sd-1")) { volume ->
                if (volume == "sd-1") {
                    mounted.remove("sd-1")
                    throw NullCursorException()
                }
                42L
            }

        assertEquals(listOf(PRIMARY_VOLUME_NAME), result.survivingVolumes)
        assertEquals(1L, scanner.lostCount())
    }

    @Test
    fun rethrowsRemovableVolumeErrorWhenVolumeIsStillMounted() {
        val mounted = setOf(PRIMARY_VOLUME_NAME, "sd-1")
        val scanner = VolumeScanner(readVolumes = { mounted })

        try {
            scanner.scanVolumes(listOf(PRIMARY_VOLUME_NAME, "sd-1")) { volume ->
                if (volume == "sd-1") {
                    throw IllegalArgumentException("Real query failure")
                }
                1L
            }
            fail("Expected LibraryQueryException")
        } catch (_: LibraryQueryException) {
            assertEquals(0L, scanner.lostCount())
        }
    }

    @Test
    fun alwaysRethrowsPrimaryVolumeError() {
        val mounted = mutableSetOf(PRIMARY_VOLUME_NAME)
        val scanner = VolumeScanner(readVolumes = { mounted.toSet() })

        try {
            scanner.scanVolumes(listOf(PRIMARY_VOLUME_NAME)) {
                mounted.clear()
                throw IllegalArgumentException("Primary error")
            }
            fail("Expected LibraryQueryException")
        } catch (_: LibraryQueryException) {
            assertEquals(0L, scanner.lostCount())
        }
    }

    @Test
    fun stripsDataFromRemovableVolumeThatDisappearsAfterItsQuery() {
        val mounted = linkedSetOf(PRIMARY_VOLUME_NAME, "sd-1")
        val scanner = VolumeScanner(readVolumes = { mounted.toSet() })

        val result =
            scanner.scanVolumes(listOf("sd-1", PRIMARY_VOLUME_NAME)) { volume ->
                if (volume == PRIMARY_VOLUME_NAME) {
                    // sd-1 disappears after sd-1 already returned rows.
                    mounted.remove("sd-1")
                }
                listOf("item-from-$volume")
            }

        assertEquals(listOf(PRIMARY_VOLUME_NAME), result.survivingVolumes)
        assertEquals(mapOf(PRIMARY_VOLUME_NAME to listOf("item-from-$PRIMARY_VOLUME_NAME")), result.perVolume)
        assertEquals(1L, scanner.lostCount())
    }

    @Test
    fun lookupOnRemovableVolumeReturnsNullWhenDisappearedAndThrowsWhenStillMounted() {
        val mounted = linkedSetOf(PRIMARY_VOLUME_NAME, "sd-1")
        val scanner = VolumeScanner(readVolumes = { mounted.toSet() })

        val disappeared =
            scanner.lookupOnVolume("sd-1") {
                mounted.remove("sd-1")
                throw IllegalArgumentException("Unmounted")
            }
        assertNull(disappeared)
        assertEquals(1L, scanner.lostCount())

        // Re-mount sd-1 and simulate a genuine failure while still mounted.
        mounted.add("sd-1")
        try {
            scanner.lookupOnVolume("sd-1") {
                throw NullCursorException()
            }
            fail("Expected LibraryQueryException")
        } catch (_: LibraryQueryException) {
            assertEquals(1L, scanner.lostCount())
        }
    }
}
