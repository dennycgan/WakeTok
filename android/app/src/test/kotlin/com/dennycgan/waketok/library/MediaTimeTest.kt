package com.dennycgan.waketok.library

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MediaTimeTest {
    @Test
    fun prefersDateTakenMilliseconds() {
        assertEquals(1_700_000_000_000L, mediaTimeMs(1_700_000_000_000L, 9L, 8L))
    }

    @Test
    fun fallsBackToModifiedSecondsConvertedToMilliseconds() {
        assertEquals(2_000L, mediaTimeMs(0L, 2L, 9L))
        assertEquals(2_000L, mediaTimeMs(null, 2L, 9L))
    }

    @Test
    fun fallsBackToAddedSecondsConvertedToMilliseconds() {
        assertEquals(3_000L, mediaTimeMs(-1L, 0L, 3L))
    }

    @Test
    fun ignoresZeroAndNegativeValues() {
        assertNull(mediaTimeMs(0L, 0L, 0L))
        assertNull(mediaTimeMs(-5L, -4L, -3L))
        assertNull(mediaTimeMs(null, null, null))
    }
}
