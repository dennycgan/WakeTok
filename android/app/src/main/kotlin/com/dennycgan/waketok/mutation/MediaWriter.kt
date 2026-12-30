package com.dennycgan.waketok.mutation

import android.app.PendingIntent
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.webkit.MimeTypeMap
import androidx.annotation.RequiresApi
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.mutation.LibraryReader.Companion.toDiskFile
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine

internal class LockRefusal(val rule: LockRule) : Exception(rule.name)

internal class ResidueRefusal(val rule: ResidueRule) : Exception(rule.name)

internal class RepairRefusal(val rule: RepairRule) : Exception(rule.name)

internal data class Placeholder(val path: String, val inode: Long)

/**
 * The only class that changes or deletes media. Every function checks the lock
 * itself, with data read at that moment, so no caller can skip it. A unit test
 * keeps such calls out of every other file.
 */
internal class MediaWriter(
    context: Context,
    private val reader: LibraryReader,
    private val locks: LockStore,
    private val journal: OperationJournal,
) {
    private val app = context.applicationContext
    private val resolver = app.contentResolver

    /** The refusing rule, or null. Changes nothing. */
    fun refusal(id: MediaId): LockRule? {
        val row = reader.row(id)
        return LockRules.refusal(
            lock = lockOrNull(),
            facts = row?.let(reader::facts),
            libraryVersion = reader.libraryVersion(),
            nowSec = System.currentTimeMillis() / 1000,
        )
    }

    /**
     * Display / PROBE only: one lock read and one library version for the whole
     * batch. Uses the rows already loaded; disk size and time are still checked
     * per file. [requireAllowed] is unchanged and still re-reads from the system.
     */
    fun refusalsForDisplay(rows: List<MediaRow>): List<Pair<MediaRow, LockRule?>> {
        val lock = lockOrNull()
        val version = reader.libraryVersion()
        val nowSec = System.currentTimeMillis() / 1000
        return rows.map { row ->
            row to
                LockRules.refusal(
                    lock = lock,
                    facts = reader.facts(row),
                    libraryVersion = version,
                    nowSec = nowSec,
                )
        }
    }

    /** The row, once the lock allows it to be changed. Reads the row once. */
    fun requireAllowed(id: MediaId): MediaRow {
        val row = reader.row(id)
        LockRules.refusal(
            lock = lockOrNull(),
            facts = row?.let(reader::facts),
            libraryVersion = reader.libraryVersion(),
            nowSec = System.currentTimeMillis() / 1000,
        )?.let { throw LockRefusal(it) }
        return row ?: throw LockRefusal(LockRule.NOT_FOUND)
    }

    // Android 11: the system asks the user.

    @RequiresApi(Build.VERSION_CODES.R)
    fun writeRequest(id: MediaId): PendingIntent {
        val row = requireAllowed(id)
        return MediaStore.createWriteRequest(resolver, listOf(reader.uriOf(row)))
    }

    /** The system deletes the file itself after the user agrees, so this is the last check. */
    @RequiresApi(Build.VERSION_CODES.R)
    fun deleteRequest(id: MediaId): PendingIntent {
        val row = requireAllowed(id)
        return MediaStore.createDeleteRequest(resolver, listOf(reader.uriOf(row)))
    }

    /** Test page only: makes a favourite, to see whether a move keeps the mark. */
    @RequiresApi(Build.VERSION_CODES.R)
    fun favouriteRequest(id: MediaId): PendingIntent {
        val row = requireAllowed(id)
        return MediaStore.createFavoriteRequest(resolver, listOf(reader.uriOf(row)), true)
    }

    /** Android 11, same storage: the system moves the file and keeps the id. */
    @RequiresApi(Build.VERSION_CODES.R)
    fun moveRow(id: MediaId, target: MoveTarget): Int {
        require(id.volumeName == target.volume) { "Not the same storage" }
        val row = requireAllowed(id)
        val values = ContentValues().apply { put(MediaStore.MediaColumns.RELATIVE_PATH, target.relativePath) }
        sameKindExtensionType(row)?.let { values.put(MediaStore.MediaColumns.MIME_TYPE, it) }
        return resolver.update(reader.uriOf(row), values, null, null)
    }

    /** Deletes one file after the lock allowed it. Used after a copy, and on Android 10. */
    fun deleteOriginal(id: MediaId): Int {
        val row = requireAllowed(id)
        return resolver.delete(reader.uriOf(row), null, null)
    }

    // Android 11: copies.

    @RequiresApi(Build.VERSION_CODES.R)
    fun createTemp(source: MediaId, target: MoveTarget, related: MediaRow?): MediaId {
        val row = requireAllowed(source)
        val values =
            ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, row.displayName)
                put(MediaStore.MediaColumns.RELATIVE_PATH, target.relativePath)
                put(MediaStore.MediaColumns.MIME_TYPE, sameKindExtensionType(row) ?: row.mimeType)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
                if (row.favourite) put(MediaStore.MediaColumns.IS_FAVORITE, 1)
            }
        val extras = Bundle()
        if (related != null) extras.putParcelable(MediaStore.QUERY_ARG_RELATED_URI, reader.uriOf(related))
        val uri = resolver.insert(reader.collection(target.volume, row.isVideo), values, extras)
            ?: throw IOException("The media library did not create a file")
        return MediaId(target.volume, ContentUris.parseId(uri))
    }

    /** On disk when this returns. The block may suspend (test hold after the first write). */
    suspend fun writeTemp(block: suspend (OutputStream) -> Unit) {
        val row = requireOwnTemp()
        val descriptor = resolver.openFileDescriptor(reader.uriOf(row), "rw") ?: throw IOException("No file")
        descriptor.use {
            block(FileOutputStream(it.fileDescriptor))
            it.fileDescriptor.sync()
        }
    }

    fun stampTemp(modifiedMs: Long) {
        val row = requireOwnTemp()
        if (!File(row.path).setLastModified(modifiedMs)) throw IOException("The time was not set")
    }

    fun publishTemp(): Int {
        val row = requireOwnTemp()
        val values = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
        return resolver.update(reader.uriOf(row), values, null, null)
    }

    fun discardTemp() {
        val row = requireOwnTemp()
        resolver.delete(reader.uriOf(row), null, null)
        if (reader.row(row.id) != null || reader.disk(row.path) != null) throw IOException("The copy is still there")
    }

    // Android 10: paths.

    /** Holds a free name with an empty file. Never touches a file that is already there. */
    fun reserveName(source: MediaId, folder: File): Placeholder {
        requireLegacyStorage()
        val row = requireAllowed(source)
        if (!folder.isDirectory) throw IOException("The target folder is missing")
        val name = File(row.path).name
        for (attempt in 0..MAX_NAMES) {
            val file = File(folder, numbered(name, attempt))
            val flags = OsConstants.O_CREAT or OsConstants.O_EXCL or OsConstants.O_WRONLY
            val descriptor =
                try {
                    Os.open(file.path, flags, OWNER_ONLY)
                } catch (error: ErrnoException) {
                    if (error.errno == OsConstants.EEXIST) continue
                    throw error
                }
            try {
                return Placeholder(file.path, Os.fstat(descriptor).toDiskFile().inode)
            } finally {
                Os.close(descriptor)
            }
        }
        throw IOException("No free name")
    }

    fun changePath(source: MediaId) {
        requireLegacyStorage()
        val entry = journal.read() ?: throw IOException("No journal")
        val row = requireAllowed(source)
        val target = entry.targetPath ?: throw IOException("No target")
        if (entry.source != source || row.path != entry.sourcePath) throw LockRefusal(LockRule.NOT_FOUND)
        if (reader.disk(row.path)?.inode != entry.sourceInode) throw LockRefusal(LockRule.UNREADABLE)
        // The rename replaces the target, so it must still be our own empty file.
        requireOwnPlaceholder(entry)
        Os.rename(row.path, target)
    }

    /** Points the row at the new path. Changes no file. */
    fun completeRowUpdate() {
        requireLegacyStorage()
        val entry = journal.read() ?: throw IOException("No journal")
        val target = entry.targetPath ?: throw IOException("No target")
        val refusal =
            RepairRules.refusal(
                entry = entry,
                rowPath = reader.row(entry.source)?.path,
                targetHasRow = reader.rowsAt(entry.source.volumeName, target).isNotEmpty(),
                target = reader.disk(target),
                sourceExists = reader.disk(entry.sourcePath) != null,
            )
        if (refusal != null) throw RepairRefusal(refusal)
        @Suppress("DEPRECATION")
        val values = ContentValues().apply { put(MediaStore.MediaColumns.DATA, target) }
        val changed = resolver.update(reader.uriOf(entry.source, entry.sourceIsVideo), values, null, null)
        if (changed != 1) throw IOException("The row was not updated")
    }

    fun discardPlaceholder() {
        val entry = journal.read() ?: throw IOException("No journal")
        val placeholder = requireOwnPlaceholder(entry)
        Os.remove(placeholder.path)
    }

    /** Asks the system to read these paths again. */
    suspend fun rescan(path: String): Uri? =
        suspendCancellableCoroutine { waiting ->
            MediaScannerConnection.scanFile(app, arrayOf(path), null) { _, uri ->
                if (waiting.isActive) waiting.resume(uri)
            }
        }

    private fun requireOwnTemp(): MediaRow {
        val temp = journal.read()?.temp
        val row = temp?.let(reader::row)
        val refusal =
            ResidueRules.tempRefusal(
                journalTempId = temp?.id,
                facts = row?.let { TempFacts(it.id.id, it.owner, it.pending) },
                lock = lockOrNull(),
                ownPackage = app.packageName,
            )
        if (refusal != null) throw ResidueRefusal(refusal)
        return row!!
    }

    private fun requireOwnPlaceholder(entry: JournalEntry): PlaceholderFacts {
        val facts =
            entry.targetPath?.let { path ->
                reader.disk(path)?.let { PlaceholderFacts(path, it.inode, it.size) }
            }
        ResidueRules.placeholderRefusal(entry.targetPath, entry.placeholderInode, facts)
            ?.let { throw ResidueRefusal(it) }
        return facts!!
    }

    private fun requireLegacyStorage() {
        check(Build.VERSION.SDK_INT == Build.VERSION_CODES.Q && Environment.isExternalStorageLegacy()) {
            "Paths may be changed only with legacy storage on Android 10"
        }
    }

    private fun lockOrNull(): LockRecord? =
        try {
            locks.read()
        } catch (_: Exception) {
            null
        }

    /**
     * MIME from the file name, only when it is the same kind as the row (photo
     * to photo, video to video). Otherwise null — the system keeps its own type.
     */
    private fun sameKindExtensionType(row: MediaRow): String? {
        val extension = row.displayName?.substringAfterLast('.', "")?.lowercase().orEmpty()
        if (extension.isEmpty()) return null
        val fromName = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: return null
        return sameKindType(row.isVideo, fromName)
    }

    internal companion object {
        private const val MAX_NAMES = 100
        private val OWNER_ONLY = OsConstants.S_IRUSR or OsConstants.S_IWUSR

        /** Null when [fromName] is not the same image/video kind as the row. */
        fun sameKindType(isVideo: Boolean, fromName: String): String? {
            val namedVideo = fromName.startsWith("video/")
            val namedImage = fromName.startsWith("image/")
            return when {
                isVideo && namedVideo -> fromName
                !isVideo && namedImage -> fromName
                else -> null
            }
        }

        fun numbered(name: String, attempt: Int): String {
            if (attempt == 0) return name
            val dot = name.lastIndexOf('.')
            return if (dot > 0) {
                "${name.substring(0, dot)} ($attempt)${name.substring(dot)}"
            } else {
                "$name ($attempt)"
            }
        }
    }
}
