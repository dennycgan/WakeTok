package com.dennycgan.waketok.mutation

import java.io.File
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PrivateRecordsTest {
    @get:Rule
    val temp = TemporaryFolder()

    private val lock = LockRecord(100, 1_000, "820:abc", setOf("external_primary", "1234-abcd"), setOf(5L, 6L), 9)

    @Test
    fun lockSurvivesARoundTrip() {
        val store = LockStore(PrivateRecords(File(temp.root, "mutation")))
        assertNull(store.read())
        store.write(lock)
        assertEquals(lock, store.read())
    }

    @Test
    fun emptyLibraryCanBeLocked() {
        val store = LockStore(PrivateRecords(temp.root))
        val empty = lock.copy(maxId = 0, sizes = emptySet(), lockedCount = 0)
        store.write(empty)
        assertEquals(empty, store.read())
    }

    @Test
    fun incompleteRecordIsNotTrusted() {
        File(temp.root, "lock").writeText("maxId=100\n")
        assertThrows(IOException::class.java) { LockStore(PrivateRecords(temp.root)).read() }
    }

    @Test
    fun namesCannotLeaveTheFolder() {
        val records = PrivateRecords(temp.root)
        for (name in listOf("../lock", "a/b", "/lock", "..", "")) {
            assertThrows(IllegalArgumentException::class.java) { records.write(name, emptyMap()) }
        }
    }

    @Test
    fun removeDeletesOnlyThatRecord() {
        val records = PrivateRecords(temp.root)
        records.write("journal", mapOf("step" to "COPYING"))
        records.write("lock", mapOf("x" to "1"))
        records.remove("journal")
        assertNull(records.read("journal"))
        assertTrue(records.read("lock") != null)
    }
}
