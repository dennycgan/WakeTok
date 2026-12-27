package com.dennycgan.waketok.image

import java.io.File
import java.io.IOException
import java.util.concurrent.Executor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ImageFilesTest {
    @get:Rule val temp = TemporaryFolder()

    private fun caches(scope: CoroutineScope) = ImageCaches(scope, Executor { it.run() }) { temp.root }

    private suspend fun ImageFiles.save(id: String): File {
        val file = write(".jpg") { it.writeText("test") }
        publish(id, file)
        return file
    }

    @Test
    fun firstWriteWaitsForBothDirectoriesToBeCleared() = runBlocking {
        val oldPreview = temp.newFolder("previews").resolve("old").apply { createNewFile() }
        val oldDisplay = temp.newFolder("display-images").resolve("old").apply { createNewFile() }
        val other = temp.newFile("unrelated")
        val files = caches(this)
        val fresh = files.previews.write(".jpg") {
            assertFalse(oldPreview.exists())
            assertFalse(oldDisplay.exists())
        }
        assertTrue(fresh.exists())
        assertTrue(other.exists())
    }

    @Test
    fun bothLayersRecreateMissingDirectoriesAfterStartup() = runBlocking {
        val files = caches(this)
        for (layer in listOf(files.previews, files.displays)) {
            val old = layer.save("same")
            val directory = old.parentFile!!
            assertTrue(old.delete())
            assertTrue(directory.delete())

            val fresh = layer.save("same")
            assertEquals(directory, fresh.parentFile)
            assertNotEquals(old.path, fresh.path)
            assertEquals("test", fresh.readText())
        }
    }

    @Test
    fun undeletableEntryDoesNotBlockCleanupOrWritesInEitherLayer() = runBlocking {
        // A non-empty directory makes File.delete() fail on both Windows and Unix.
        val blocked = temp.newFolder("previews", "blocked")
        val child = blocked.resolve("child").apply { createNewFile() }
        val other = temp.newFolder("display-images").resolve("old").apply { createNewFile() }
        val files = caches(this)

        val preview = files.previews.save("first")
        assertTrue(child.exists())
        assertFalse(other.exists())
        assertTrue(preview.isFile)
        assertTrue(files.displays.save("first").isFile)
    }

    @Test
    fun previewAndDisplayEvictOnlyTheirOwnOldestEntries() = runBlocking {
        val files = caches(this)
        val previews = (1..3).map { files.previews.save("item-$it") }
        val displays = (1..2).map { files.displays.save("item-$it") }
        assertTrue((previews + displays).all { it.exists() })
        files.previews.save("fourth")
        assertFalse(previews.first().exists())
        assertTrue(displays.first().exists())
        files.displays.save("third")
        assertFalse(displays.first().exists())
        assertTrue((previews.drop(1) + displays.last()).all { it.exists() })
    }

    @Test
    fun retryPublishesANewPathAndReplacesOldestPosition() = runBlocking {
        val files = caches(this).displays
        val first = files.save("first")
        val second = files.save("second")
        val retry = files.save("first")
        assertNotEquals(first.path, retry.path)
        assertFalse(first.exists())
        assertTrue(second.exists())
        files.save("third")
        assertFalse(second.exists())
        assertTrue(retry.exists())
    }

    @Test
    fun cancelledOrFailedWriteLeavesNoFileAndDoesNotEvict() = runBlocking {
        val files = caches(this).displays
        val first = files.save("first")
        val second = files.save("second")
        for (failure in listOf(CancellationException(), IOException())) {
            try {
                files.write(".webp") {
                    it.writeText("incomplete")
                    throw failure
                }
                fail("write should fail")
            } catch (error: Exception) {
                assertEquals(failure, error)
            }
        }
        assertEquals(setOf(first, second), first.parentFile!!.listFiles()!!.toSet())
    }

    @Test
    fun discardAndReleaseNeverRemoveAnUnrelatedFile() = runBlocking {
        val files = caches(this).previews
        val old = files.save("first")
        val other = files.save("other")
        val draft = files.write(".jpg") {}
        files.discard(draft)
        assertFalse(draft.exists())
        assertTrue(old.exists())
        files.release("first")
        files.release("first")
        assertFalse(old.exists())
        assertTrue(other.exists())
    }
}
