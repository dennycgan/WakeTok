package com.dennycgan.waketok.mutation

import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.media.MediaScannerConnection
import android.os.Build
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.mutation.LibraryReader.Companion.toDiskFile
import com.dennycgan.waketok.mutation.LibraryReader.Companion.uriOf
import java.io.IOException
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

internal class LockRefusal(val rule: LockRule) : Exception(rule.name)

internal class ResidueRefusal(val rule: ResidueRule) : Exception(rule.name)

internal class RepairRefusal(val rule: RepairRule) : Exception(rule.name)

internal data class Placeholder(val path: String, val inode: Long)

/** The system dialog that asks the user to allow a change. Only the screen shows it. */
internal class WriteConfirmation(val intent: PendingIntent?)

/**
 * The writing half of the lowest layer: bare system calls without any check.
 * Only [MediaWriter] may call them. A unit test keeps them out of every other file.
 */
internal interface MediaWriteCalls {
    fun systemWriteRequest(row: MediaRow): WriteConfirmation

    fun systemDeleteRequest(row: MediaRow): WriteConfirmation

    fun systemDeleteRow(row: MediaRow): Int

    fun systemMoveRow(row: MediaRow, relativePath: String, mimeType: String?): Int

    fun systemSetRowPath(id: MediaId, isVideo: Boolean, path: String): Int

    /** Creates a new empty file and returns its inode, or null when the name is taken. */
    fun systemCreateEmptyFile(path: String): Long?

    fun systemRename(from: String, to: String)

    fun systemRemovePlaceholder(path: String)

    suspend fun systemRescan(path: String)
}

internal class SystemMediaWriteCalls(context: Context) : MediaWriteCalls {
    private val app = context.applicationContext
    private val resolver = app.contentResolver

    override fun systemWriteRequest(row: MediaRow): WriteConfirmation {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) throw IllegalStateException("No write request")
        return WriteConfirmation(MediaStore.createWriteRequest(resolver, listOf(uriOf(row.id, row.isVideo))))
    }

    override fun systemDeleteRequest(row: MediaRow): WriteConfirmation {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) throw IllegalStateException("No delete request")
        return WriteConfirmation(MediaStore.createDeleteRequest(resolver, listOf(uriOf(row.id, row.isVideo))))
    }

    override fun systemDeleteRow(row: MediaRow): Int = resolver.delete(uriOf(row.id, row.isVideo), null, null)

    override fun systemMoveRow(row: MediaRow, relativePath: String, mimeType: String?): Int {
        val values = ContentValues().apply { put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath) }
        mimeType?.let { values.put(MediaStore.MediaColumns.MIME_TYPE, it) }
        return resolver.update(uriOf(row.id, row.isVideo), values, null, null)
    }

    override fun systemSetRowPath(id: MediaId, isVideo: Boolean, path: String): Int {
        @Suppress("DEPRECATION")
        val values = ContentValues().apply { put(MediaStore.MediaColumns.DATA, path) }
        return resolver.update(uriOf(id, isVideo), values, null, null)
    }

    override fun systemCreateEmptyFile(path: String): Long? {
        val flags = OsConstants.O_CREAT or OsConstants.O_EXCL or OsConstants.O_WRONLY
        val descriptor =
            try {
                Os.open(path, flags, OsConstants.S_IRUSR or OsConstants.S_IWUSR)
            } catch (error: ErrnoException) {
                if (error.errno == OsConstants.EEXIST) return null
                throw error
            }
        try {
            return Os.fstat(descriptor).toDiskFile().inode
        } finally {
            Os.close(descriptor)
        }
    }

    override fun systemRename(from: String, to: String) = Os.rename(from, to)

    override fun systemRemovePlaceholder(path: String) = Os.remove(path)

    override suspend fun systemRescan(path: String) {
        // A scanner that never answers must not hold up every later move.
        withTimeoutOrNull(RESCAN_TIMEOUT_MS) {
            suspendCancellableCoroutine<Unit> { waiting ->
                MediaScannerConnection.scanFile(app, arrayOf(path), null) { _, _ ->
                    if (waiting.isActive) waiting.resume(Unit)
                }
            }
        } ?: throw IOException("The rescan did not finish")
    }

    private companion object {
        const val RESCAN_TIMEOUT_MS = 30_000L
    }
}

/**
 * The only class that changes media. Every function checks the lock itself,
 * with data read at that moment, so no caller can skip it.
 */
internal class MediaWriter(
    private val reader: MediaReads,
    private val calls: MediaWriteCalls,
    private val locks: LockStore,
    private val journal: OperationJournal,
) {
    /** The row, once the lock allows it to be changed. Reads the row once. */
    fun requireAllowed(id: MediaId): MediaRow {
        val row = reader.row(id)
        LockRules.refusal(
            lock = lockOrNull(),
            facts = row?.let { reader.facts(it) },
            libraryVersion = reader.libraryVersion(),
            nowSec = reader.nowSec(),
        )?.let { throw LockRefusal(it) }
        return row ?: throw LockRefusal(LockRule.NOT_FOUND)
    }

    // Android 11: the system asks the user.

    fun writeRequest(id: MediaId): WriteConfirmation = calls.systemWriteRequest(requireAllowed(id))

    /** Android 11: the system deletes after the user agrees. Last lock check before the dialog. */
    fun deleteRequest(id: MediaId): WriteConfirmation = calls.systemDeleteRequest(requireAllowed(id))

    /** Android 10 (and post-copy): deletes one row after the lock allowed it. */
    fun deleteRow(id: MediaId): Int = calls.systemDeleteRow(requireAllowed(id))

    /** Android 11, same storage: the system moves the file and keeps the id. */
    fun moveRow(id: MediaId, target: MoveTarget): Int {
        require(id.volumeName == target.volume) { "Not the same storage" }
        val row = requireAllowed(id)
        return calls.systemMoveRow(row, target.relativePath, sameKindExtensionType(row))
    }

    // Android 10: paths.

    /** Holds a free name with an empty file. Never touches a file that is already there. */
    fun reserveName(source: MediaId, folder: String): Placeholder {
        requireLegacyStorage()
        val row = requireAllowed(source)
        if (!reader.isFolder(folder)) throw IOException("The target folder is missing")
        val name = row.fileName
        for (attempt in 0..MAX_NAMES) {
            val path = "$folder/${numbered(name, attempt)}"
            val inode = calls.systemCreateEmptyFile(path) ?: continue
            return Placeholder(path, inode)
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
        calls.systemRename(row.path, target)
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
        val changed = calls.systemSetRowPath(entry.source, entry.sourceIsVideo, target)
        if (changed != 1) throw IOException("The row was not updated")
    }

    fun discardPlaceholder() {
        val entry = journal.read() ?: throw IOException("No journal")
        val placeholder = requireOwnPlaceholder(entry)
        calls.systemRemovePlaceholder(placeholder.path)
    }

    /** Asks the system to read this path again. */
    suspend fun rescan(path: String) = calls.systemRescan(path)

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
        check(reader.sdkInt == Build.VERSION_CODES.Q && reader.isLegacyStorage()) {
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
        val fromName = reader.typeOfExtension(extension) ?: return null
        return sameKindType(row.isVideo, fromName)
    }

    internal companion object {
        private const val MAX_NAMES = 100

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
