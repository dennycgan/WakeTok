package com.dennycgan.waketok.mutation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Cap A5.0 §4c: extension MIME only when photo↔photo or video↔video. */
class SameKindTypeTest {
    @Test
    fun photoKeepsImageExtensionType() {
        assertEquals("image/jpeg", MediaWriter.sameKindType(isVideo = false, fromName = "image/jpeg"))
        assertEquals("image/png", MediaWriter.sameKindType(isVideo = false, fromName = "image/png"))
    }

    @Test
    fun videoKeepsVideoExtensionType() {
        assertEquals("video/mp4", MediaWriter.sameKindType(isVideo = true, fromName = "video/mp4"))
        assertEquals("video/x-msvideo", MediaWriter.sameKindType(isVideo = true, fromName = "video/x-msvideo"))
    }

    @Test
    fun photoIgnoresVideoExtensionType() {
        assertNull(MediaWriter.sameKindType(isVideo = false, fromName = "video/mp4"))
        assertNull(MediaWriter.sameKindType(isVideo = false, fromName = "video/x-msvideo"))
    }

    @Test
    fun videoIgnoresImageExtensionType() {
        assertNull(MediaWriter.sameKindType(isVideo = true, fromName = "image/jpeg"))
        assertNull(MediaWriter.sameKindType(isVideo = true, fromName = "image/png"))
    }

    @Test
    fun otherTypesAreIgnored() {
        assertNull(MediaWriter.sameKindType(isVideo = false, fromName = "application/octet-stream"))
        assertNull(MediaWriter.sameKindType(isVideo = true, fromName = "audio/mpeg"))
        assertNull(MediaWriter.sameKindType(isVideo = false, fromName = "text/plain"))
    }
}
