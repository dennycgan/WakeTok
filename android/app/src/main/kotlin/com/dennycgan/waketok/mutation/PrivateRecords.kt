package com.dennycgan.waketok.mutation

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.Properties

/**
 * Small records in the app's own folder. This file may write files, but only
 * inside [root], which is always the app's private storage. It never touches
 * media.
 */
internal class PrivateRecords(private val root: File) {
    fun read(name: String): Map<String, String>? {
        val file = fileFor(name)
        if (!file.isFile) return null
        val properties = Properties()
        file.inputStream().use { properties.load(it) }
        // Without the end mark the record is incomplete and must not be trusted.
        if (properties.getProperty(END_MARK) != "1") throw IOException("Incomplete record")
        return properties.stringPropertyNames().filter { it != END_MARK }
            .associateWith { properties.getProperty(it) }
    }

    /** On disk before this returns. A crash leaves the old record or the new one. */
    fun write(name: String, values: Map<String, String>) {
        val target = fileFor(name)
        if (!root.isDirectory && !root.mkdirs() && !root.isDirectory) throw IOException("No folder")
        val draft = fileFor("$name.draft")
        val properties = Properties()
        values.forEach { (key, value) -> properties.setProperty(key, value) }
        properties.setProperty(END_MARK, "1")
        FileOutputStream(draft).use { output ->
            properties.store(output, null)
            output.fd.sync()
        }
        // Replaces an existing record in one step, also where unit tests run on Windows.
        Files.move(draft.toPath(), target.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
    }

    fun remove(name: String) {
        val file = fileFor(name)
        if (file.exists() && !file.delete()) throw IOException("Record not removed")
    }

    private fun fileFor(name: String): File {
        require(NAME.matches(name)) { "Not a record name" }
        val file = File(root, name)
        if (file.canonicalFile.parentFile != root.canonicalFile) throw IOException("Outside the app folder")
        return file
    }

    private companion object {
        const val END_MARK = "end"
        val NAME = Regex("[a-z]+(\\.draft)?")
    }
}

internal class LockStore(private val records: PrivateRecords) {
    /** A damaged record throws. The caller refuses every write until it is set again. */
    fun read(): LockRecord? {
        val values = records.read(NAME) ?: return null
        return LockRecord(
            maxId = values.getValue("maxId").toLong(),
            lockedAtSec = values.getValue("lockedAtSec").toLong(),
            libraryVersion = values.getValue("libraryVersion"),
            volumes = values.getValue("volumes").split(',').filter { it.isNotEmpty() }.toSet(),
            sizes = values.getValue("sizes").split(',').filter { it.isNotEmpty() }.map { it.toLong() }.toSet(),
            lockedCount = values.getValue("lockedCount").toInt(),
        )
    }

    fun write(lock: LockRecord) {
        records.write(
            NAME,
            mapOf(
                "maxId" to lock.maxId.toString(),
                "lockedAtSec" to lock.lockedAtSec.toString(),
                "libraryVersion" to lock.libraryVersion,
                "volumes" to lock.volumes.sorted().joinToString(","),
                "sizes" to lock.sizes.sorted().joinToString(","),
                "lockedCount" to lock.lockedCount.toString(),
            ),
        )
    }

    private companion object {
        const val NAME = "lock"
    }
}
