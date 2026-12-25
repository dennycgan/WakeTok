package com.dennycgan.waketok.image

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PixelSizeTest {
    private val screen = PixelSize(1080, 2400)

    @Test
    fun smallerImagesAreNeverEnlarged() {
        val small = PixelSize(240, 100)
        assertEquals(small, small.fitInside(screen))
        assertEquals(small, small.fitInside(PixelSize.PREVIEW))
    }

    @Test
    fun landscapeAndLargeImagesFitPortraitScreen() {
        assertEquals(PixelSize(1080, 810), PixelSize(12000, 9000).fitInside(screen))
        assertEquals(PixelSize(1080, 1920), PixelSize(2160, 3840).fitInside(screen))
    }

    @Test
    fun tallImagesFitByHeightWithAtLeastOnePixelOnEachAxis() {
        assertEquals(PixelSize(108, 2400), PixelSize(1080, 24000).fitInside(screen))
        assertEquals(PixelSize(1, 512), PixelSize(1, 100000).fitInside(PixelSize.PREVIEW))
    }

    @Test
    fun quarterTurnsSwapEncodedVideoDimensionsExactlyOnce() {
        val portrait = PixelSize(1080, 1920)
        for (rotation in listOf(90, 270)) {
            val original = PixelSize.upright(1920, 1080, rotation)
            assertEquals(portrait, original)
            assertEquals(portrait, previewDimensions(original, PixelSize(288, 512)))
        }
        assertEquals(portrait, PixelSize.upright(1080, 1920, 0))
        assertEquals(portrait, PixelSize.upright(1080, 1920, 180))
    }

    @Test
    fun missingOrInvalidDimensionsAndUnknownRotationAreNotGuessed() {
        assertNull(PixelSize.upright(null, 320, 90))
        assertNull(PixelSize.upright(320, null, 270))
        assertNull(PixelSize.upright(320, 0, 0))
        assertNull(PixelSize.upright(-1, 320, 180))
        assertNull(PixelSize.upright(640, 480, null))
        assertNull(PixelSize.upright(640, 480, 45))
    }

    @Test
    fun tallScreenshotToleratesOneShortEdgePixelAtPreviewScale() {
        val screenshot = PixelSize(1000, 25600)
        assertEquals(screenshot, previewDimensions(screenshot, PixelSize(19, 512)))
        assertEquals(screenshot, previewDimensions(screenshot, PixelSize(21, 512)))
        assertFalse(screenshot.matchesPreview(PixelSize(22, 512)))
        assertTrue(PixelSize(25600, 1000).matchesPreview(PixelSize(512, 19)))
    }

    @Test
    fun embeddedCoverNeedsRetryEvenWhenBothImagesAreLandscape() {
        val video = PixelSize(1920, 1080)
        val cover = PixelSize(400, 300)
        assertFalse(video.matchesPreview(cover))
        assertEquals(cover, previewDimensions(video, cover))
        assertEquals(video, previewDimensions(video, PixelSize(512, 288)))
    }

    @Test
    fun unknownOriginalOrMismatchedReplacementUsesFinalBitmapSize() {
        val poster = PixelSize(1200, 900)
        assertEquals(PixelSize(512, 384), previewDimensions(null, poster))
        assertEquals(PixelSize(512, 384), previewDimensions(PixelSize(720, 1280), poster))
        assertEquals(PixelSize(80, 50), previewDimensions(null, PixelSize(80, 50)))
    }
}
