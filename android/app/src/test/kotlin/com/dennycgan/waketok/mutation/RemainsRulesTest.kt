package com.dennycgan.waketok.mutation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RemainsRulesTest {
    @Test
    fun missingStorageIsNotBothGone() =
        assertEquals("UNABLE_TO_CONFIRM", RemainsRules.check(volumePresent = false, fileExists = false, rowExists = false))

    @Test
    fun bothGoneOnlyWhenStorageIsPresent() =
        assertNull(RemainsRules.check(volumePresent = true, fileExists = false, rowExists = false))

    @Test
    fun eachRemainder() {
        assertEquals("FILE_AND_ROW_REMAIN", RemainsRules.check(true, fileExists = true, rowExists = true))
        assertEquals("FILE_REMAINS", RemainsRules.check(true, fileExists = true, rowExists = false))
        assertEquals("ROW_REMAINS", RemainsRules.check(true, fileExists = false, rowExists = true))
    }
}
