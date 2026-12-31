package com.dennycgan.waketok.mutation

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RemainsRulesTest {
    @Test
    fun bothGoneOnPresentVolumeIsSuccess() {
        assertNull(RemainsRules.check(volumePresent = true, fileExists = false, rowExists = false))
    }

    @Test
    fun missingVolumeIsUnableToConfirm() {
        assertEquals(
            RemainsRule.UNABLE_TO_CONFIRM,
            RemainsRules.check(volumePresent = false, fileExists = false, rowExists = false),
        )
        assertEquals(
            RemainsRule.UNABLE_TO_CONFIRM,
            RemainsRules.check(volumePresent = false, fileExists = true, rowExists = true),
        )
    }

    @Test
    fun remainingPartsAreNamed() {
        assertEquals(
            RemainsRule.FILE_AND_ROW_REMAIN,
            RemainsRules.check(volumePresent = true, fileExists = true, rowExists = true),
        )
        assertEquals(
            RemainsRule.FILE_REMAINS,
            RemainsRules.check(volumePresent = true, fileExists = true, rowExists = false),
        )
        assertEquals(
            RemainsRule.ROW_REMAINS,
            RemainsRules.check(volumePresent = true, fileExists = false, rowExists = true),
        )
    }
}
