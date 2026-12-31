package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import org.junit.Assert.assertEquals
import org.junit.Test

class MoveTargetRulesTest {
    private fun folder(n: Long, path: String?, volume: String = PRIMARY) =
        MoveFolder(FolderId(volume, n), path, MediaId(volume, n))

    private fun source(path: String? = "DCIM/Camera/", video: Boolean = false, volume: String = PRIMARY) =
        MoveSource(MediaId(volume, 50), video, FolderId(volume, 1), path)

    private val all =
        listOf(
            folder(1, "DCIM/Camera/"),
            folder(2, "Pictures/Trips/"),
            folder(3, "Movies/Clips/"),
            folder(4, "Download/"),
            folder(5, "/"),
            folder(6, ""),
            folder(7, null),
            folder(8, "Android/media/app/"),
            folder(9, "android/data/"),
            folder(10, "DCIM/Other/", CARD),
            folder(11, "dcim/Lower/"),
            folder(12, "MOVIES/Upper/"),
            folder(13, "Pictures/../Download/"),
        )

    private fun targets(sdk: Int, source: MoveSource, folders: List<MoveFolder> = all): List<Long> {
        val result = MoveTargetRules.targets(sdk, source, folders)
        assertEquals(source.folder, result.current)
        return result.targets.map { it.bucketId }
    }

    @Test
    fun android11PhotoGoesToDcimAndPictures() = assertEquals(listOf(2L, 11L), targets(30, source()))

    @Test
    fun android11VideoAlsoGoesToMovies() = assertEquals(listOf(2L, 3L, 11L, 12L), targets(30, source(video = true)))

    @Test
    fun android11SourceUnderAndroidHasNoTargets() {
        assertEquals(emptyList<Long>(), targets(30, source("Android/media/app/")))
        assertEquals(emptyList<Long>(), targets(34, source("ANDROID/media/", video = true)))
    }

    @Test
    fun android11SourceElsewhereCanMoveIn() {
        assertEquals(listOf(2L, 11L), targets(30, source("Download/")))
        assertEquals(listOf(2L, 11L), targets(30, source("/")))
    }

    @Test
    fun android11CardStaysOnTheCard() =
        assertEquals(listOf(10L), targets(30, source(volume = CARD)))

    @Test
    fun android10InternalStorageGoesAnywhere() {
        val expected = listOf(2L, 3L, 4L, 11L, 12L)
        assertEquals(expected, targets(29, source()))
        assertEquals(expected, targets(29, source(video = true)))
    }

    @Test
    fun android10CardHasNoTargets() = assertEquals(emptyList<Long>(), targets(29, source(volume = CARD)))

    @Test
    fun sameFolderInOtherCaseIsNotATarget() =
        assertEquals(emptyList<Long>(), targets(30, source(), listOf(folder(20, "dcim/camera"))))

    @Test
    fun currentFolderIsReturnedWithoutTargets() {
        val result = MoveTargetRules.targets(30, source(), emptyList())
        assertEquals(MoveTargets(FolderId(PRIMARY, 1), emptyList()), result)
    }
}
