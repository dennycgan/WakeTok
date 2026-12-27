package com.dennycgan.waketok

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FolderIdTest {
    @Test
    fun roundTripIncludingNegativeBucketIds() {
        val primary = FolderId("external_primary", -15)
        assertEquals("external_primary:-15", primary.encode())
        assertEquals(primary, FolderId.parse(primary.encode()))

        val removable = FolderId("1234-ABCD", 42)
        assertEquals(removable, FolderId.parse("1234-ABCD:42"))
    }

    @Test
    fun rejectsInvalidIdentifiers() {
        assertNull(FolderId.parse(""))
        assertNull(FolderId.parse(":1"))
        assertNull(FolderId.parse("external_primary:"))
        assertNull(FolderId.parse("external_primary:1.5"))
        assertNull(FolderId.parse("external_primary:1|2"))
    }
}
