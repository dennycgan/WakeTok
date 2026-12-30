package com.dennycgan.waketok.mutation

import android.app.PendingIntent
import android.content.Context
import android.os.Build
import android.util.Log
import com.dennycgan.waketok.MediaId
import com.dennycgan.waketok.mutation.LibraryReader.Companion.toHex
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext

internal enum class Result { MOVED, KEPT_BOTH, DELETED, CANCELLED, REFUSED, FAILED, CLEANED }

internal data class Outcome(
    val result: Result,
    val reason: String = "",
    val newId: MediaId? = null,
    val finalName: String? = null,
)

private class Stopped : Exception()

/** The parts that need a screen, and the hook that lets a test stop at a step. */
internal interface MutationScreen {
    /** True when the user allowed it. */
    suspend fun confirm(request: PendingIntent): Boolean

    suspend fun reached(step: Step)

    /**
     * Test page only: called after the first block of a copy is on disk. Not a
     * journal step. The real product ignores this.
     */
    suspend fun afterFirstBlock()

    fun progress(done: Long, total: Long)
}

/** Runs one operation at a time. All reading and copying is off the interface thread. */
internal class MutationEngine(context: Context, private val screen: MutationScreen) {
    val reader = LibraryReader(context)
    private val records = PrivateRecords(File(context.applicationContext.filesDir, "mutation"))
    private val locks = LockStore(records)
    private val journal = OperationJournal(records)
    val writer = MediaWriter(context, reader, locks, journal)
    private val busy = Mutex()
    private val cancelled = AtomicBoolean(false)
    private val byPath = Build.VERSION.SDK_INT == Build.VERSION_CODES.Q

    fun lock(): LockRecord? = locks.read()

    fun unfinished(): JournalEntry? = journal.read()

    fun cancel() = cancelled.set(true)

    /** Locks everything that exists now, once. */
    suspend fun ensureLock(): LockRecord = io { locks.read() ?: reader.lockSnapshot().also(locks::write) }

    /** Locks everything again. Refused while an operation is unfinished. */
    suspend fun lockAgain(): LockRecord? =
        exclusive(null) {
            if (journal.read() != null) null else reader.lockSnapshot().also(locks::write)
        }

    suspend fun moveWithinStorage(id: MediaId, target: MoveTarget): Outcome =
        operation { if (byPath) moveByPath(id, target) else moveByRow(id, target) }

    suspend fun copyThenDelete(id: MediaId, target: MoveTarget): Outcome =
        operation { copy(id, target) }

    suspend fun deletePermanently(id: MediaId): Outcome =
        operation {
            val row = writer.requireAllowed(id)
            val entry = journal.save(started(OperationKind.DELETE, row))
            if (byPath) {
                writer.deleteOriginal(id)
            } else if (!screen.confirm(writer.deleteRequest(id))) {
                journal.clear()
                return@operation Outcome(Result.CANCELLED)
            }
            // The system reports success even when the file is still there.
            when (val left = remains(entry)) {
                "UNABLE_TO_CONFIRM" -> {
                    journal.clear()
                    Outcome(Result.FAILED, "UNABLE_TO_CONFIRM")
                }
                null -> {
                    journal.clear()
                    Outcome(Result.DELETED)
                }
                else -> {
                    journal.clear()
                    Outcome(Result.FAILED, left)
                }
            }
        }

    /** Test page only. */
    suspend fun makeFavourite(id: MediaId): Outcome =
        operation {
            if (byPath) return@operation Outcome(Result.FAILED, "NOT_ON_ANDROID_10")
            Outcome(if (screen.confirm(writer.favouriteRequest(id))) Result.CLEANED else Result.CANCELLED)
        }

    /** Finishes or cleans up what an interruption left. Never deletes a published file. */
    suspend fun finishInterrupted(): Outcome =
        operation(resume = true) {
            val entry = journal.read() ?: return@operation Outcome(Result.CLEANED, "NOTHING_UNFINISHED")
            when (entry.kind) {
                OperationKind.COPY -> finishCopy(entry)
                OperationKind.MOVE_PATH -> finishPath(entry)
                OperationKind.MOVE_ROW -> {
                    val row = reader.row(entry.source)
                    journal.clear()
                    if (row != null && row.path != entry.sourcePath) {
                        Outcome(Result.MOVED, newId = row.id, finalName = row.displayName)
                    } else {
                        Outcome(Result.CLEANED, if (row == null) "ROW_MISSING" else "NOT_MOVED")
                    }
                }
                OperationKind.DELETE -> {
                    when (val left = remains(entry)) {
                        "UNABLE_TO_CONFIRM" -> {
                            journal.clear()
                            Outcome(Result.FAILED, "UNABLE_TO_CONFIRM")
                        }
                        null -> {
                            journal.clear()
                            Outcome(Result.DELETED)
                        }
                        else -> {
                            journal.clear()
                            Outcome(Result.CLEANED, left)
                        }
                    }
                }
            }
        }

    // Android 11, same storage.
    private suspend fun moveByRow(id: MediaId, target: MoveTarget): Outcome {
        val before = writer.requireAllowed(id)
        val disk = reader.disk(before.path) ?: throw LockRefusal(LockRule.UNREADABLE)
        journal.save(started(OperationKind.MOVE_ROW, before))
        if (!screen.confirm(writer.writeRequest(id))) {
            journal.clear()
            return Outcome(Result.CANCELLED)
        }
        writer.moveRow(id, target)
        screen.reached(Step.PATH_CHANGED)
        return verifyMoved(id, before, disk, target)
    }

    // Android 10, same storage.
    private suspend fun moveByPath(id: MediaId, target: MoveTarget): Outcome {
        val before = writer.requireAllowed(id)
        val disk = reader.disk(before.path) ?: throw LockRefusal(LockRule.UNREADABLE)
        val rootPath = before.path.removeSuffix(before.relativePath.orEmpty() + before.displayName.orEmpty())
        if (rootPath == before.path) throw IOException("The storage root is unknown")
        var entry = journal.save(started(OperationKind.MOVE_PATH, before))
        val name = writer.reserveName(id, File(rootPath, target.relativePath))
        entry =
            journal.save(
                entry.copy(step = Step.NAME_RESERVED, targetPath = name.path, placeholderInode = name.inode),
            )
        screen.reached(Step.NAME_RESERVED)
        writer.changePath(id)
        screen.reached(Step.PATH_CHANGED)
        entry = journal.save(entry.copy(step = Step.PATH_CHANGED))
        writer.completeRowUpdate()
        return verifyMoved(id, before, disk, target)
    }

    private fun verifyMoved(id: MediaId, before: MediaRow, disk: DiskFile, target: MoveTarget): Outcome {
        val after = reader.row(id) ?: return Outcome(Result.FAILED, "ROW_MISSING")
        val problem =
            when {
                !after.relativePath.equals(target.relativePath, ignoreCase = true) -> "NOT_IN_TARGET"
                reader.disk(after.path)?.size != disk.size -> "SIZE_DIFFERS"
                reader.disk(before.path) != null && before.path != after.path -> "OLD_PATH_STILL_THERE"
                !canRead(after) -> "NOT_READABLE"
                else -> null
            }
        if (problem != null) return Outcome(Result.FAILED, problem, id, after.displayName)
        journal.clear()
        return Outcome(Result.MOVED, newId = id, finalName = after.displayName)
    }

    // Android 11: copy, check, publish, check the original again, delete it.
    private suspend fun copy(id: MediaId, target: MoveTarget): Outcome {
        if (byPath) return Outcome(Result.FAILED, "NOT_ON_ANDROID_10")
        val before = writer.requireAllowed(id)
        val disk = reader.disk(before.path) ?: throw LockRefusal(LockRule.UNREADABLE)
        val root = reader.rootOf(target.volume) ?: return Outcome(Result.FAILED, "TARGET_STORAGE_MISSING")
        if (root.usableSpace < disk.size + SPARE_BYTES) return Outcome(Result.FAILED, "NOT_ENOUGH_SPACE")
        try {
            reader.openOriginal(before).use { it.read() }
        } catch (error: Exception) {
            return Outcome(Result.FAILED, "ORIGINAL_BYTES_UNAVAILABLE ${error.javaClass.simpleName}")
        }
        var entry = journal.save(started(OperationKind.COPY, before))
        if (!screen.confirm(writer.writeRequest(id))) {
            journal.clear()
            return Outcome(Result.CANCELLED)
        }
        try {
            val temp = writer.createTemp(id, target, reader.sameKindIn(target, before.isVideo))
            entry = journal.save(entry.copy(step = Step.TEMP_CREATED, temp = temp))
            val copied = copyBytes(before, disk.size)
            entry = journal.save(entry.copy(step = Step.COPIED))
            screen.reached(Step.COPIED)
            val tempRow = reader.row(temp) ?: throw IOException("The copy is missing")
            val written = reader.openPlain(tempRow).use { input -> LibraryReader.sha256(input) { stopIfCancelled() } }
            if (written != copied) throw IOException("The copy differs")
            writer.stampTemp(disk.modifiedMs)
            stopIfCancelled()
            entry = journal.save(entry.copy(step = Step.READY_TO_PUBLISH))
            screen.reached(Step.READY_TO_PUBLISH)
            stopIfCancelled()
        } catch (error: Throwable) {
            val reason = if (error is Stopped) null else describe(error)
            val cleaned = removeCopy(entry)
            if (error !is Exception) throw error
            return if (reason == null && cleaned) {
                Outcome(Result.CANCELLED)
            } else {
                Outcome(Result.FAILED, "${reason ?: "CANCELLED"} cleaned=$cleaned")
            }
        }
        val temp = entry.temp!!
        // Only publishTemp failures re-query the pending state. Errors after that are keepBoth.
        try {
            writer.publishTemp()
        } catch (error: Exception) {
            return afterPublishError(entry, temp, error)
        }
        return afterPublish(entry, temp, disk)
    }

    /** After a successful publishTemp: check the copy, then delete the original. */
    private suspend fun afterPublish(entry: JournalEntry, temp: MediaId, disk: DiskFile): Outcome {
        val current = journal.save(entry.copy(step = Step.PUBLISHED))
        val published = reader.row(temp)
        if (published == null || published.pending) {
            val cleaned = removeCopy(current)
            return Outcome(Result.FAILED, "COPY_NOT_PUBLISHED cleaned=$cleaned")
        }
        val copyDisk = reader.disk(published.path)
        val unsure =
            when {
                copyDisk?.size != disk.size -> "COPY_SIZE_DIFFERS"
                kotlin.math.abs(copyDisk.modifiedSec - disk.modifiedSec) > FAT_SECONDS -> "COPY_TIME_DIFFERS"
                !canRead(published) -> "COPY_NOT_READABLE"
                else -> null
            }
        if (unsure != null) return keepBoth(unsure, temp)
        screen.reached(Step.PUBLISHED)
        originalChanged(current)?.let { return keepBoth(it, temp) }
        try {
            writer.deleteOriginal(entry.source)
        } catch (error: Exception) {
            // Do not run publish/delete again. If the original is already gone, this finished.
            if (remains(current) == null) {
                screen.reached(Step.ORIGINAL_DELETED)
                journal.clear()
                return Outcome(Result.MOVED, newId = temp, finalName = reader.row(temp)?.displayName)
            }
            return keepBoth(describe(error), temp)
        }
        remains(current)?.let { return keepBoth(it, temp) }
        screen.reached(Step.ORIGINAL_DELETED)
        journal.clear()
        return Outcome(Result.MOVED, newId = temp, finalName = reader.row(temp)?.displayName)
    }

    /** Only for publishTemp failures. Re-reads whether the copy is still pending. */
    private fun afterPublishError(entry: JournalEntry, temp: MediaId, error: Exception): Outcome {
        if (temp.volumeName !in reader.volumes()) {
            return Outcome(Result.FAILED, "STORAGE_MISSING ${describe(error)}")
        }
        val published = reader.row(temp)
        return when {
            published == null -> {
                journal.clear()
                Outcome(Result.FAILED, "PUBLISH_FAILED_TEMP_GONE ${describe(error)}")
            }
            published.pending -> {
                val cleaned = removeCopy(entry)
                Outcome(Result.FAILED, "PUBLISH_FAILED cleaned=$cleaned ${describe(error)}")
            }
            else -> {
                // publishTemp threw but the row is already published — keep both, do not delete again.
                keepBoth("PUBLISH_THREW_BUT_PUBLISHED ${describe(error)}", temp)
            }
        }
    }

    private suspend fun copyBytes(source: MediaRow, expected: Long): String {
        val digest = MessageDigest.getInstance("SHA-256")
        var done = 0L
        var first = true
        reader.openOriginal(source).use { input ->
            writer.writeTemp { output ->
                val buffer = ByteArray(1 shl 18)
                while (true) {
                    stopIfCancelled()
                    val read = input.read(buffer)
                    if (read < 0) break
                    output.write(buffer, 0, read)
                    digest.update(buffer, 0, read)
                    done += read
                    screen.progress(done, expected)
                    if (first) {
                        first = false
                        screen.afterFirstBlock()
                    }
                }
            }
        }
        if (done != expected) throw IOException("Read $done of $expected bytes")
        return digest.digest().toHex()
    }

    private fun originalChanged(entry: JournalEntry): String? {
        val row = reader.row(entry.source)
        val disk = reader.disk(entry.sourcePath)
        val time =
            OriginalChangeRules.check(
                rowPath = row?.path,
                rowSize = row?.size,
                rowModifiedSec = row?.modifiedSec,
                disk = disk,
                entry = entry,
                libraryVersion = reader.libraryVersion(),
            )
        if (time != null) return time
        if (row != null && !canRead(row)) return "ORIGINAL_NOT_READABLE"
        return null
    }

    private fun keepBoth(reason: String, temp: MediaId): Outcome {
        journal.clear()
        return Outcome(Result.KEPT_BOTH, reason, temp, reader.row(temp)?.displayName)
    }

    /** True when nothing of the copy is left. Otherwise the journal stays for a later try. */
    private fun removeCopy(entry: JournalEntry): Boolean =
        try {
            if (entry.temp != null) writer.discardTemp()
            journal.clear()
            true
        } catch (_: Exception) {
            false
        }

    private fun finishCopy(entry: JournalEntry): Outcome {
        val temp = entry.temp
        if (temp == null) {
            journal.clear()
            return Outcome(Result.CLEANED, "NO_COPY_RECORDED")
        }
        val volumes = reader.volumes()
        // Pending copy on a present volume is cleaned even if the original's card is gone.
        if (temp.volumeName in volumes) {
            val row = reader.row(temp)
            if (row != null && row.pending) {
                writer.discardTemp()
                journal.clear()
                return Outcome(Result.CLEANED, "UNPUBLISHED_COPY_REMOVED")
            }
        } else {
            return Outcome(Result.FAILED, "STORAGE_MISSING")
        }
        if (entry.source.volumeName !in volumes) {
            return Outcome(Result.FAILED, "STORAGE_MISSING")
        }
        val row = reader.row(temp)
        val original = remains(entry)
        if (row == null && original == null) {
            journal.clear()
            return Outcome(Result.FAILED, "BOTH_MISSING")
        }
        journal.clear()
        return when {
            row == null -> Outcome(Result.CLEANED, "NO_COPY original=${original ?: "MISSING"}")
            original != null -> Outcome(Result.KEPT_BOTH, original, temp, row.displayName)
            else -> Outcome(Result.MOVED, newId = temp, finalName = row.displayName)
        }
    }

    private suspend fun finishPath(entry: JournalEntry): Outcome {
        val target = entry.targetPath
        if (target == null) {
            journal.clear()
            return Outcome(Result.CLEANED, "NOT_MOVED")
        }
        val atTarget = reader.disk(target)
        val moved = atTarget?.inode == entry.sourceInode && atTarget.size == entry.sourceSize
        if (!moved) {
            val sourceExists = reader.disk(entry.sourcePath) != null
            Log.i(
                TAG,
                "finishPath not-moved id=${entry.source.encode()} step=${entry.step} " +
                    "size=${entry.sourceSize} inode=${entry.sourceInode} " +
                    "sourceExists=$sourceExists targetExists=${atTarget != null} " +
                    "targetInode=${atTarget?.inode} targetSize=${atTarget?.size}",
            )
            if (atTarget != null) {
                try {
                    writer.discardPlaceholder()
                } catch (error: ResidueRefusal) {
                    Log.i(TAG, "finishPath left foreign placeholder rule=${error.rule}")
                } catch (error: Exception) {
                    Log.i(TAG, "finishPath placeholder ${describe(error)}")
                }
            }
            if (!sourceExists) {
                journal.clear()
                return Outcome(Result.FAILED, "FILE_NOT_FOUND")
            }
            journal.clear()
            return Outcome(Result.CLEANED, "NOT_MOVED")
        }
        val volume = entry.source.volumeName
        val oldRow = reader.row(entry.source)
        val how =
            when {
                oldRow?.path == target -> "ALREADY_UPDATED"
                oldRow != null && reader.rowsAt(volume, target).isEmpty() -> {
                    writer.completeRowUpdate()
                    "ROW_COMPLETED"
                }
                else -> {
                    writer.rescan(target)
                    // Only now, because this can also drop rows of files whose name starts the same.
                    if (oldRow?.path == entry.sourcePath) writer.rescan(entry.sourcePath)
                    "RESCANNED"
                }
            }
        val row = reader.rowsAt(volume, target).singleOrNull()
            ?: return Outcome(Result.FAILED, "$how ROW_MISSING")
        journal.clear()
        return Outcome(Result.MOVED, how, row.id, row.displayName)
    }

    private fun started(kind: OperationKind, row: MediaRow): JournalEntry {
        val disk = reader.disk(row.path) ?: throw LockRefusal(LockRule.UNREADABLE)
        return JournalEntry(
            kind = kind,
            step = Step.STARTED,
            source = row.id,
            sourceIsVideo = row.isVideo,
            sourcePath = row.path,
            sourceSize = disk.size,
            sourceModifiedSec = disk.modifiedSec,
            sourceModifiedMs = disk.modifiedMs,
            sourceInode = disk.inode,
            libraryVersion = reader.libraryVersion(),
        )
    }

    /** What is left of the original, or null when the file and the row are both gone. */
    private fun remains(entry: JournalEntry): String? =
        RemainsRules.check(
            volumePresent = entry.source.volumeName in reader.volumes(),
            fileExists = reader.disk(entry.sourcePath) != null,
            rowExists = reader.row(entry.source) != null,
        )

    private fun canRead(row: MediaRow): Boolean =
        try {
            reader.openPlain(row).use { it.read() >= 0 }
        } catch (_: Exception) {
            false
        }

    private fun stopIfCancelled() {
        if (cancelled.get()) throw Stopped()
    }

    private suspend fun operation(resume: Boolean = false, block: suspend () -> Outcome): Outcome =
        exclusive(Outcome(Result.REFUSED, "BUSY")) {
            if (!resume && journal.read() != null) return@exclusive Outcome(Result.REFUSED, "UNFINISHED_OPERATION")
            cancelled.set(false)
            try {
                block()
            } catch (error: LockRefusal) {
                // A refusal before the first change leaves nothing to finish.
                if (journal.read()?.step == Step.STARTED) journal.clear()
                Outcome(Result.REFUSED, "LOCK_${error.rule}")
            } catch (error: Exception) {
                val entry = journal.read()
                if (entry?.step == Step.STARTED && entry.kind != OperationKind.DELETE) journal.clear()
                Outcome(Result.FAILED, describe(error))
            }
        }

    private suspend fun <T> exclusive(whenBusy: T, block: suspend () -> T): T {
        if (!busy.tryLock()) return whenBusy
        try {
            return io(block)
        } finally {
            busy.unlock()
        }
    }

    private suspend fun <T> io(block: suspend () -> T): T = withContext(Dispatchers.IO) { block() }

    private fun describe(error: Throwable): String = "${error.javaClass.simpleName}: ${error.message.orEmpty()}"

    private companion object {
        const val TAG = "WakeTokMutation"
        const val SPARE_BYTES = 16L * 1024 * 1024

        /** FAT32 stores even seconds only. Compares the copy with the original, nothing else. */
        const val FAT_SECONDS = 2L
    }
}
