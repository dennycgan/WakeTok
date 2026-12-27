package com.dennycgan.waketok.library

import com.dennycgan.waketok.MediaId
import org.junit.Assert.assertEquals
import org.junit.Test

class MediaSortTest {
    @Test
    fun newestFirstThenMissingTimesLast() {
        val newest = asset("external_primary", 1, 30)
        val older = asset("external_primary", 2, 10)
        val missing = asset("external_primary", 3, null)
        assertEquals(
            listOf(newest, older, missing),
            sortLibraryAssets(listOf(missing, older, newest)),
        )
    }

    @Test
    fun sameTimeSortsVolumeThenIdDescending() {
        val lowVolumeLowId = asset("aaaa-1111", 1, 50)
        val lowVolumeHighId = asset("aaaa-1111", 9, 50)
        val highVolume = asset("external_primary", 2, 50)
        assertEquals(
            listOf(highVolume, lowVolumeHighId, lowVolumeLowId),
            sortLibraryAssets(listOf(lowVolumeLowId, highVolume, lowVolumeHighId)),
        )
    }

    @Test
    fun missingTimesStillSortByVolumeThenIdDescending() {
        val first = asset("external_primary", 8, null)
        val second = asset("aaaa-1111", 20, null)
        val third = asset("aaaa-1111", 3, null)
        assertEquals(
            listOf(first, second, third),
            sortLibraryAssets(listOf(third, first, second)),
        )
    }

    private fun asset(volume: String, id: Long, timeMs: Long?) =
        LibraryAsset(MediaId(volume, id), isVideo = false, timeMs = timeMs)
}
