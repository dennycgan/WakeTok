package com.dennycgan.waketok.library

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class LibraryStateTokenTest {
    private data class Row(
        val volume: String,
        val id: Long,
        val isVideo: Boolean,
        val bucketId: Long?,
        val displayName: String?,
        val timeMs: Long?,
    )

    private fun checksumFor(rows: List<Row>): Long {
        val accumulator = VolumeChecksumAccumulator()
        for (row in rows) {
            accumulator.add(
                volumeName = row.volume,
                id = row.id,
                isVideo = row.isVideo,
                bucketId = row.bucketId,
                displayName = row.displayName,
                timeMs = row.timeMs,
            )
        }
        return accumulator.checksum()
    }

    @Test
    fun api29ChecksumIsOrderIndependent() {
        val a = Row(PRIMARY_VOLUME_NAME, 1L, false, 100L, "alpha.jpg", 1000L)
        val b = Row(PRIMARY_VOLUME_NAME, 2L, true, 200L, "beta.mp4", 2000L)
        val c = Row(PRIMARY_VOLUME_NAME, 3L, false, null, null, null)

        val forward = checksumFor(listOf(a, b, c))
        val reversed = checksumFor(listOf(c, b, a))
        val rotated = checksumFor(listOf(b, c, a))

        assertEquals(forward, reversed)
        assertEquals(forward, rotated)
    }

    @Test
    fun api29ChecksumChangesOnRenameFolderMoveAddRemoveTimeAndMediaType() {
        val baseRow = Row(PRIMARY_VOLUME_NAME, 1L, false, 100L, "alpha.jpg", 1000L)
        val secondRow = Row(PRIMARY_VOLUME_NAME, 2L, true, 200L, "beta.mp4", 2000L)
        val base = checksumFor(listOf(baseRow, secondRow))

        assertNotEquals(base, checksumFor(listOf(baseRow.copy(displayName = "renamed.jpg"), secondRow)))
        assertNotEquals(base, checksumFor(listOf(baseRow.copy(bucketId = 101L), secondRow)))
        assertNotEquals(base, checksumFor(listOf(baseRow.copy(timeMs = 1001L), secondRow)))
        assertNotEquals(base, checksumFor(listOf(baseRow.copy(isVideo = true), secondRow)))
        assertNotEquals(base, checksumFor(listOf(baseRow)))
        assertNotEquals(
            base,
            checksumFor(
                listOf(
                    baseRow,
                    secondRow,
                    Row(PRIMARY_VOLUME_NAME, 3L, false, 100L, "gamma.jpg", 3000L),
                ),
            ),
        )
    }

    @Test
    fun api29StateChangesOnVolumeListVersionAndLostCount() {
        val primary = VolumeChecksumEntry(PRIMARY_VOLUME_NAME, "v1", 1234L, 2L)
        val removable = VolumeChecksumEntry("sd-1", "v1", 5678L, 1L)

        val base = buildApi29LibraryState(listOf(primary), lostVolumeCount = 0L)
        assertNotEquals(base, buildApi29LibraryState(listOf(primary, removable), lostVolumeCount = 0L))
        assertNotEquals(base, buildApi29LibraryState(listOf(primary.copy(version = "v2")), lostVolumeCount = 0L))
        assertNotEquals(base, buildApi29LibraryState(listOf(primary), lostVolumeCount = 1L))
        assertEquals(
            buildApi29LibraryState(listOf(primary, removable), lostVolumeCount = 0L),
            buildApi29LibraryState(listOf(removable, primary), lostVolumeCount = 0L),
        )
    }

    @Test
    fun api30StateIsOrderIndependentAndChangesOnVersionGenerationVolumeAndLostCount() {
        val primary = VolumeVersionGeneration(PRIMARY_VOLUME_NAME, "v1", 10L)
        val removable = VolumeVersionGeneration("sd-1", "v1", 5L)

        val base = buildApi30LibraryState(listOf(primary, removable), lostVolumeCount = 0L)
        assertEquals(base, buildApi30LibraryState(listOf(removable, primary), lostVolumeCount = 0L))

        assertNotEquals(base, buildApi30LibraryState(listOf(primary), lostVolumeCount = 0L))
        assertNotEquals(
            base,
            buildApi30LibraryState(listOf(primary.copy(version = "v2"), removable), lostVolumeCount = 0L),
        )
        assertNotEquals(
            base,
            buildApi30LibraryState(listOf(primary.copy(generation = 11L), removable), lostVolumeCount = 0L),
        )
        assertNotEquals(base, buildApi30LibraryState(listOf(primary, removable), lostVolumeCount = 1L))
    }
}
