package com.dennycgan.waketok.library

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PresentationDisplayNameTest {
    private val known =
        setOf("mov", "mp4", "jpg", "jpeg", "png", "avi")

    private fun stem(name: String?): String? =
        presentationDisplayName(name) { extension ->
            known.contains(extension.lowercase())
        }

    @Test
    fun stripsOnlyTheFinalKnownExtension() {
        assertEquals("Talk Vol.1", stem("Talk Vol.1.mov"))
        assertEquals("Talk Vol.1", stem("Talk Vol.1"))
        assertEquals("x.avi", stem("x.avi.mp4"))
    }

    @Test
    fun extensionMatchIsCaseInsensitiveViaCallerPredicate() {
        assertEquals("Clip", stem("Clip.MOV"))
        assertEquals("Clip", stem("Clip.Mp4"))
    }

    @Test
    fun keepsUnknownExtensionsAndNamesWithoutADot() {
        assertEquals("notes.txt", stem("notes.txt"))
        assertEquals("readme", stem("readme"))
    }

    @Test
    fun keepsLeadingDotNamesAndTrailingDotNames() {
        assertEquals(".avi", stem(".avi"))
        assertEquals("clip.", stem("clip."))
    }

    @Test
    fun emptyOrNullReturnsNull() {
        assertNull(stem(null))
        assertNull(stem(""))
    }

    @Test
    fun keepsChineseStemWhenExtensionIsKnown() {
        assertEquals("家庭旅行", stem("家庭旅行.jpg"))
        assertEquals("家庭旅行.备忘", stem("家庭旅行.备忘"))
    }

    @Test
    fun multipleDotsStripOnlyTheLastKnownExtension() {
        assertEquals("archive.tar.gz", stem("archive.tar.gz"))
        assertEquals("photo.final", stem("photo.final.jpeg"))
    }
}
