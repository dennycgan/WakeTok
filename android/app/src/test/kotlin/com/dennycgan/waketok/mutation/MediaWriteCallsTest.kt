package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.guards.appDir
import com.dennycgan.waketok.guards.collectMainSources
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Calls that can change or delete a file may stand only in MediaWriter, behind
 * the lock. PrivateRecords may write in the app's own folder. The two older
 * files below write only their own cache files, with an exact number of calls.
 */
class MediaWriteCallsTest {
    private val calls =
        Regex(
            listOf(
                """\.(delete|deleteRecursively|deleteOnExit|renameTo|createNewFile|setLastModified|setWritable)\(""",
                // digest.update only computes a hash.
                """(?<!\bdigest)\.(insert|update|bulkInsert|applyBatch|call)\(""",
                """\bnewUpdate\(|\bnewDelete\(|\bnewInsert\(|\bContentValues\(""",
                """\b(FileOutputStream|FileWriter|RandomAccessFile|PrintWriter|AutoCloseOutputStream)\(""",
                """\b(openOutputStream|outputStream|bufferedWriter|writeText|writeBytes|appendText|appendBytes|copyTo|copyRecursively)\(""",
                """\bopen(File|AssetFile|TypedAssetFile)Descriptor\((?![^)\n]*\)?[^)\n]*, "r")""",
                """\bParcelFileDescriptor\.open\(""",
                """\bOs\.(?!lstat\b|stat\b|fstat\b)\w+\(""",
                """\bFiles\.(write|copy|move|delete|create|newOutputStream|newBufferedWriter|set)\w*\(""",
                """\bcreate(Write|Delete|Trash|Favorite)Request\(""",
                """\bsaveAttributes\(|\bcreateTempFile\(""",
            ).joinToString("|"),
        )

    private fun count(source: String): Int = source.lines().sumOf { calls.findAll(it.substringBefore("//")).count() }

    @Test
    fun onlyTheWriterMayChangeMedia() {
        val sources = collectMainSources(appDir()).filter { "/generated/" !in it.relativePath }
        assertTrue(sources.any { it.relativePath.startsWith("src/debug/") })
        val found =
            sources.associate { it.relativePath.substringAfterLast("/waketok/") to count(it.text) }
                .filterValues { it > 0 }
        assertTrue(found.getValue(WRITER) > 0)
        assertTrue(found.getValue(RECORDS) > 0)
        assertEquals(CACHE_FILES, found - WRITER - RECORDS)
    }

    @Test
    fun everyKindOfWriteIsRecognised() {
        val writes =
            listOf(
                "file.delete()",
                "file.renameTo(other)",
                "resolver.delete(uri, null, null)",
                "resolver.update(uri, values, null, null)",
                "resolver.insert(uri, values)",
                "resolver.openOutputStream(uri)",
                "resolver.openFileDescriptor(uri, \"w\")",
                "resolver.openFileDescriptor(reader.uriOf(row), \"rw\")",
                "FileOutputStream(path)",
                "file.outputStream()",
                "Os.rename(a, b)",
                "Os.open(path, flags, mode)",
                "Files.move(a, b)",
                "MediaStore.createDeleteRequest(resolver, uris)",
                "exif.saveAttributes()",
            )
        for (line in writes) assertTrue(line, count(line) > 0)
    }

    @Test
    fun readsAreNotReported() {
        val reads =
            listOf(
                "resolver.openFileDescriptor(uri, \"r\")",
                "resolver.openFileDescriptor(uriOf(row), \"r\")",
                "Os.lstat(path)",
                "file.inputStream()",
                "digest.update(buffer, 0, read)",
                "resolver.query(uri, null, null, null)",
            )
        for (line in reads) assertEquals(line, 0, count(line))
    }

    private companion object {
        const val WRITER = "mutation/MediaWriter.kt"
        const val RECORDS = "mutation/PrivateRecords.kt"
        val CACHE_FILES =
            mapOf(
                "image/DisplayImages.kt" to 8,
                "image/ImageFiles.kt" to 4,
                "playback/PreviewPlayer.kt" to 1,
            )
    }
}
