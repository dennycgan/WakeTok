package com.dennycgan.waketok

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MediaIdTest {
    @Test
    fun roundTripPrimaryAndRemovableVolumes() {
        val primary = MediaId("external_primary", 1234)
        assertEquals("external_primary:1234", primary.encode())
        assertEquals(primary, MediaId.parse(primary.encode()))

        val removable = MediaId("1234-ABCD", 88)
        assertEquals(removable, MediaId.parse("1234-ABCD:88"))
    }

    @Test
    fun splitsOnTheLastColon() {
        assertEquals(MediaId("vol:ume", 7), MediaId.parse("vol:ume:7"))
    }

    @Test
    fun rejectsInvalidIdentifiers() {
        assertNull(MediaId.parse(""))
        assertNull(MediaId.parse("nocolon"))
        assertNull(MediaId.parse(":123"))
        assertNull(MediaId.parse("external_primary:"))
        assertNull(MediaId.parse("external_primary:12a"))
        assertNull(MediaId.parse("external_primary:12|34"))
        assertNull(MediaId.parse("external|primary:12"))
    }
}
