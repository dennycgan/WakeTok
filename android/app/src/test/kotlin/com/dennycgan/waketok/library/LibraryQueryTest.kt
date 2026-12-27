package com.dennycgan.waketok.library

import org.junit.Assert.assertEquals
import org.junit.Test

class LibraryQueryTest {
    @Test
    fun selectionAddsTrashedOnlyFromApi30() {
        assertEquals("is_pending=0", LibraryQuery.selection(29))
        assertEquals("is_pending=0 AND is_trashed=0", LibraryQuery.selection(30))
        assertEquals("is_pending=0 AND is_trashed=0", LibraryQuery.selection(33))
    }
}
