package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId

internal enum class MoveFailure {
    UNAUTHORIZED,
    ASSET_UNAVAILABLE,
    ALBUM_UNAVAILABLE,
    ALBUM_NOT_WRITABLE,
    CANCELLED,
    UNKNOWN,
}

internal sealed interface MoveOutcome {
    data class Moved(val id: MediaId, val newDisplayName: String?) : MoveOutcome

    data class Failed(val failure: MoveFailure) : MoveOutcome
}

internal sealed interface DeleteOutcome {
    data object Deleted : DeleteOutcome

    data class Failed(val failure: MoveFailure) : DeleteOutcome
}

internal enum class Recovery { NOTHING, FINISHED, CLEARED, KEPT, ABANDONED, SKIPPED }

/** The link between one move and the screen that started it. */
internal interface MoveGate {
    /** True when the user allowed it and the move is committed. */
    suspend fun confirm(request: WriteConfirmation): Boolean

    /** False when the screen went away first. Once true, the move runs to its end. */
    fun commit(): Boolean
}

internal class MoveStop(val failure: MoveFailure, val reason: String) : Exception(reason)

private class Recovered(val result: Recovery, val row: MediaRow? = null)

/** The steps of a move and of its recovery. [MutationSession] runs one at a time. */
internal class MutationEngine(
    private val reader: MediaReads,
    private val locks: LockStore,
    private val journal: OperationJournal,
    private val writer: MediaWriter,
    private val log: (String) -> Unit,
) {
    private val byPath = reader.sdkInt == ANDROID_10

    fun logStorageMode() {
        if (byPath) log("legacyStorage=${reader.isLegacyStorage()}")
    }

    /** Locks everything that exists now, unless a valid lock is already there. */
    fun ensureLock(stillAllowed: () -> Boolean) {
        val current =
            try {
                locks.read()
            } catch (_: Exception) {
                log("lock unreadable")
                null
            }
        if (current != null && current.libraryVersion == reader.libraryVersion()) return
        val start = System.nanoTime()
        val lock = reader.lockSnapshot()
        // A lock without storage, or taken while access was lost, would be wrong for good.
        if (lock.volumes.isEmpty()) {
            log("lock skipped reason=NO_STORAGE")
            return
        }
        if (!stillAllowed()) {
            log("lock skipped reason=NO_ACCESS")
            return
        }
        locks.write(lock)
        val ms = (System.nanoTime() - start) / 1_000_000
        log("lock set count=${lock.lockedCount} maxId=${lock.maxId} volumes=${lock.volumes.size} ms=$ms")
    }

    fun listTargets(id: MediaId?, catalog: MoveCatalog): MoveTargets {
        val source = id?.let(catalog::source) ?: throw MoveStop(MoveFailure.ASSET_UNAVAILABLE, "NO_ASSET")
        return MoveTargetRules.targets(reader.sdkInt, source, catalog.folders())
    }

    suspend fun move(id: MediaId?, folderId: FolderId?, catalog: MoveCatalog, gate: MoveGate): MoveOutcome {
        val start = System.nanoTime()
        var waitMs = 0L
        // Time spent inside confirm() is waiting on the system write dialog.
        val timed =
            object : MoveGate {
                override suspend fun confirm(request: WriteConfirmation): Boolean {
                    val waited = System.nanoTime()
                    return try {
                        gate.confirm(request)
                    } finally {
                        waitMs += (System.nanoTime() - waited) / 1_000_000
                    }
                }

                override fun commit(): Boolean = gate.commit()
            }
        log("move start")
        val outcome =
            try {
                run(id, folderId, catalog, timed)
            } catch (stop: MoveStop) {
                if (stop.failure != MoveFailure.CANCELLED) log("move refused reason=${stop.reason}")
                MoveOutcome.Failed(stop.failure)
            } catch (error: Exception) {
                log("move failed ${describe(error)}")
                MoveOutcome.Failed(MoveFailure.UNKNOWN)
            }
        val total = (System.nanoTime() - start) / 1_000_000
        val ms = (total - waitMs).coerceAtLeast(0)
        val result =
            when (outcome) {
                is MoveOutcome.Moved -> "MOVED"
                is MoveOutcome.Failed -> outcome.failure.name
            }
        log("move end result=$result ms=$ms waitMs=$waitMs")
        return outcome
    }

    suspend fun deleteAsset(id: MediaId?, gate: MoveGate): DeleteOutcome {
        val start = System.nanoTime()
        var waitMs = 0L
        val timed =
            object : MoveGate {
                override suspend fun confirm(request: WriteConfirmation): Boolean {
                    val waited = System.nanoTime()
                    return try {
                        gate.confirm(request)
                    } finally {
                        waitMs += (System.nanoTime() - waited) / 1_000_000
                    }
                }

                override fun commit(): Boolean = gate.commit()
            }
        log("delete start")
        val outcome =
            try {
                runDelete(id, timed)
            } catch (stop: MoveStop) {
                if (stop.failure != MoveFailure.CANCELLED) log("delete refused reason=${stop.reason}")
                DeleteOutcome.Failed(stop.failure)
            } catch (error: LockRefusal) {
                log("delete refused reason=LOCK_${error.rule}")
                DeleteOutcome.Failed(
                    if (error.rule == LockRule.NOT_FOUND) MoveFailure.ASSET_UNAVAILABLE else MoveFailure.UNKNOWN,
                )
            } catch (error: Exception) {
                log("delete failed ${describe(error)}")
                DeleteOutcome.Failed(MoveFailure.UNKNOWN)
            }
        val total = (System.nanoTime() - start) / 1_000_000
        val ms = (total - waitMs).coerceAtLeast(0)
        val result =
            when (outcome) {
                is DeleteOutcome.Deleted -> "DELETED"
                is DeleteOutcome.Failed -> outcome.failure.name
            }
        log("delete end result=$result ms=$ms waitMs=$waitMs")
        return outcome
    }

    private suspend fun runDelete(id: MediaId?, gate: MoveGate): DeleteOutcome {
        val lock =
            try {
                locks.read()
            } catch (_: Exception) {
                null
            } ?: throw LockRefusal(LockRule.NO_LOCK)
        if (lock.libraryVersion != reader.libraryVersion()) throw LockRefusal(LockRule.LIBRARY_CHANGED)
        if (byPath && !reader.isLegacyStorage()) throw MoveStop(MoveFailure.UNKNOWN, "NO_LEGACY_STORAGE")

        finishInterrupted(abandonIfStuck = true)

        val mediaId = id ?: throw MoveStop(MoveFailure.ASSET_UNAVAILABLE, "NO_ASSET")
        val before =
            try {
                reader.row(mediaId)
            } catch (error: Exception) {
                throw MoveStop(MoveFailure.UNKNOWN, "ROW_QUERY ${describe(error)}")
            } ?: throw MoveStop(MoveFailure.ASSET_UNAVAILABLE, "NO_ASSET")

        val sourcePath = before.path
        val volume = mediaId.volumeName
        val allowed: Boolean
        if (byPath) {
            if (!gate.commit()) throw MoveStop(MoveFailure.CANCELLED, "CANCELLED")
            // Lock again in the same call path as the delete itself.
            try {
                writer.deleteRow(mediaId)
            } catch (refusal: LockRefusal) {
                throw refusal
            } catch (error: Exception) {
                // System/IO error: do not delete again; settle by what remains.
                log("delete row failed ${describe(error)}")
            }
            allowed = true
        } else {
            val request = writer.deleteRequest(mediaId)
            allowed = gate.confirm(request)
        }

        return settleDelete(
            volume = volume,
            sourcePath = sourcePath,
            id = mediaId,
            allowed = allowed,
        )
    }

    private suspend fun settleDelete(
        volume: String,
        sourcePath: String,
        id: MediaId,
        allowed: Boolean,
    ): DeleteOutcome {
        val remains =
            try {
                RemainsRules.check(
                    volumePresent = volume in reader.volumes(),
                    fileExists = reader.disk(sourcePath) != null,
                    rowExists = reader.row(id) != null,
                )
            } catch (error: Exception) {
                log("delete remains failed ${describe(error)}")
                return DeleteOutcome.Failed(MoveFailure.UNKNOWN)
            }
        when (remains) {
            null -> return DeleteOutcome.Deleted
            RemainsRule.FILE_AND_ROW_REMAIN ->
                return if (!allowed) {
                    DeleteOutcome.Failed(MoveFailure.CANCELLED)
                } else {
                    DeleteOutcome.Failed(MoveFailure.UNKNOWN)
                }
            RemainsRule.FILE_REMAINS -> {
                try {
                    writer.rescan(sourcePath)
                } catch (error: Exception) {
                    log("delete rescan failed ${describe(error)}")
                }
                return DeleteOutcome.Failed(MoveFailure.UNKNOWN)
            }
            RemainsRule.ROW_REMAINS,
            RemainsRule.UNABLE_TO_CONFIRM,
            -> return DeleteOutcome.Failed(MoveFailure.UNKNOWN)
        }
    }

    private suspend fun run(id: MediaId?, folderId: FolderId?, catalog: MoveCatalog, gate: MoveGate): MoveOutcome {
        val lock =
            try {
                locks.read()
            } catch (_: Exception) {
                null
            } ?: throw LockRefusal(LockRule.NO_LOCK)
        if (lock.libraryVersion != reader.libraryVersion()) throw LockRefusal(LockRule.LIBRARY_CHANGED)
        if (byPath && !reader.isLegacyStorage()) throw MoveStop(MoveFailure.UNKNOWN, "NO_LEGACY_STORAGE")

        finishInterrupted(abandonIfStuck = true)

        val source = id?.let(catalog::source) ?: throw MoveStop(MoveFailure.ASSET_UNAVAILABLE, "NO_ASSET")
        val row = reader.row(source.id) ?: throw MoveStop(MoveFailure.ASSET_UNAVAILABLE, "NO_ASSET")

        val folder = folderId?.let { wanted -> catalog.folders().firstOrNull { it.id == wanted } }
            ?: throw MoveStop(MoveFailure.ALBUM_UNAVAILABLE, "NO_FOLDER")
        val onDisk = folderOnDisk(folder, row)
        if (onDisk == null || !reader.isFolder(onDisk)) throw MoveStop(MoveFailure.ALBUM_UNAVAILABLE, "NO_FOLDER_ON_DISK")

        val relative = MoveTargetRules.normalise(folder.relativePath)
        if (relative == null || !MoveTargetRules.allows(reader.sdkInt, source, folder)) {
            throw MoveStop(MoveFailure.ALBUM_NOT_WRITABLE, "FOLDER_NOT_ALLOWED")
        }
        val target = MoveTarget(folder.id.volumeName, relative)
        return if (byPath) moveByPath(source.id, target, onDisk, gate) else moveByRow(source.id, target, onDisk, gate)
    }

    private fun folderOnDisk(folder: MoveFolder, source: MediaRow): String? {
        val volume = folder.id.volumeName
        val root =
            reader.rootOf(volume)
                ?: (if (source.id.volumeName == volume) rootFrom(source) else null)
                ?: reader.row(folder.member)?.let(::rootFrom)
                ?: return null
        val relative = folder.relativePath?.trim('/').orEmpty()
        val path = if (relative.isEmpty()) root else "$root/$relative"
        return path.takeIf(LockRules::isPlainAbsolutePath)
    }

    private fun rootFrom(row: MediaRow): String? {
        val relative = row.relativePath?.trim('/') ?: return null
        val suffix = if (relative.isEmpty()) "/${row.fileName}" else "/$relative/${row.fileName}"
        return if (row.path.endsWith(suffix, ignoreCase = true)) row.path.dropLast(suffix.length) else null
    }

    // Android 11, same storage.
    private suspend fun moveByRow(id: MediaId, target: MoveTarget, onDisk: String, gate: MoveGate): MoveOutcome {
        val before = writer.requireAllowed(id)
        val disk = reader.disk(before.path) ?: throw LockRefusal(LockRule.UNREADABLE)
        journal.save(started(OperationKind.MOVE_ROW, before, disk))
        try {
            if (!gate.confirm(writer.writeRequest(id))) throw MoveStop(MoveFailure.CANCELLED, "CANCELLED")
            // The lock comes first, so a file that changed meanwhile is reported by its rule.
            writer.requireAllowed(id)
            if (!reader.isFolder(onDisk)) throw MoveStop(MoveFailure.ALBUM_UNAVAILABLE, "NO_FOLDER_ON_DISK")
            writer.moveRow(id, target)
            return verified(id, before, disk, target)
        } finally {
            clearQuietly()
        }
    }

    // Android 10, same storage.
    private suspend fun moveByPath(id: MediaId, target: MoveTarget, onDisk: String, gate: MoveGate): MoveOutcome {
        val before = writer.requireAllowed(id)
        val disk = reader.disk(before.path) ?: throw LockRefusal(LockRule.UNREADABLE)
        var entry = journal.save(started(OperationKind.MOVE_PATH, before, disk))
        try {
            if (!gate.commit()) throw MoveStop(MoveFailure.CANCELLED, "CANCELLED")
            val name = writer.reserveName(id, onDisk)
            entry =
                journal.save(
                    entry.copy(step = Step.NAME_RESERVED, targetPath = name.path, placeholderInode = name.inode),
                )
        } catch (error: Exception) {
            clearQuietly()
            throw error
        }
        try {
            writer.changePath(id)
            journal.save(entry.copy(step = Step.PATH_CHANGED))
            writer.completeRowUpdate()
            return verified(id, before, disk, target)
        } catch (error: Exception) {
            log("move error ${describe(error)}, recovering")
            val recovered = recover(abandonIfStuck = false)
            val row = recovered.row
            if (recovered.result != Recovery.FINISHED || row == null) throw error
            // Recovery keeps the file findable. Success still needs the same checks.
            problem(row, before, disk, target)?.let { throw MoveStop(MoveFailure.UNKNOWN, it) }
            return moved(row, before)
        }
    }

    private fun verified(id: MediaId, before: MediaRow, disk: DiskFile, target: MoveTarget): MoveOutcome {
        val after = reader.row(id) ?: throw MoveStop(MoveFailure.UNKNOWN, "ROW_MISSING")
        problem(after, before, disk, target)?.let { throw MoveStop(MoveFailure.UNKNOWN, it) }
        clearQuietly()
        return moved(after, before)
    }

    /** The system reports success even when nothing moved. */
    private fun problem(after: MediaRow, before: MediaRow, disk: DiskFile, target: MoveTarget): String? =
        when {
            after.id.volumeName != target.volume -> "NOT_IN_TARGET"
            !MoveTargetRules.normalise(after.relativePath).equals(target.relativePath, ignoreCase = true) -> "NOT_IN_TARGET"
            reader.disk(after.path)?.size != disk.size -> "SIZE_DIFFERS"
            reader.disk(before.path) != null && before.path != after.path -> "OLD_PATH_STILL_THERE"
            !reader.canRead(after) -> "NOT_READABLE"
            else -> null
        }

    private fun moved(after: MediaRow, before: MediaRow): MoveOutcome {
        val name = after.displayName?.takeIf { it.isNotEmpty() } ?: after.fileName
        val old = before.displayName?.takeIf { it.isNotEmpty() } ?: before.fileName
        return MoveOutcome.Moved(after.id, name.takeIf { it != old })
    }

    /**
     * Finishes or cleans up what an interruption left. Never deletes a real file.
     * A moved file that the library still does not show keeps its record, unless
     * [abandonIfStuck].
     */
    suspend fun finishInterrupted(abandonIfStuck: Boolean): Recovery = recover(abandonIfStuck).result

    private suspend fun recover(abandonIfStuck: Boolean): Recovered {
        val entry =
            try {
                journal.read() ?: return Recovered(Recovery.NOTHING)
            } catch (_: Exception) {
                return cleared("JOURNAL_UNREADABLE")
            }
        return when (entry.kind) {
            OperationKind.MOVE_ROW -> {
                val row =
                    try {
                        reader.row(entry.source)
                    } catch (_: Exception) {
                        null
                    }
                cleared(
                    when {
                        row == null -> "MOVE_ROW ROW_MISSING"
                        row.path != entry.sourcePath -> "MOVE_ROW MOVED"
                        else -> "MOVE_ROW NOT_MOVED"
                    },
                )
            }
            OperationKind.MOVE_PATH -> finishPath(entry, abandonIfStuck)
        }
    }

    private suspend fun finishPath(entry: JournalEntry, abandonIfStuck: Boolean): Recovered {
        val target = entry.targetPath ?: return cleared("NOT_MOVED")
        val atTarget =
            try {
                reader.disk(target)
            } catch (error: Exception) {
                return stuck("TARGET_UNREADABLE ${describe(error)}", abandonIfStuck)
            }
        val moved = atTarget?.inode == entry.sourceInode && atTarget.size == entry.sourceSize
        if (!moved) {
            if (atTarget != null) {
                try {
                    writer.discardPlaceholder()
                } catch (error: Exception) {
                    log("recovery left placeholder ${describe(error)}")
                }
            }
            val sourceExists =
                try {
                    reader.disk(entry.sourcePath) != null
                } catch (_: Exception) {
                    false
                }
            return cleared(if (sourceExists) "NOT_MOVED" else "FILE_NOT_FOUND")
        }

        val volume = entry.source.volumeName
        var how = "RESCANNED"
        var row: MediaRow? = null
        try {
            val oldRow = reader.row(entry.source)
            if (oldRow?.path == target) {
                how = "ALREADY_UPDATED"
                row = reader.rowsAt(volume, target).singleOrNull()
            } else if (oldRow != null && reader.rowsAt(volume, target).isEmpty()) {
                try {
                    writer.completeRowUpdate()
                    how = "ROW_COMPLETED"
                    row = reader.rowsAt(volume, target).singleOrNull()
                } catch (error: Exception) {
                    log("recovery row update failed ${describe(error)}")
                }
            }
            if (row == null) {
                how = "RESCANNED"
                writer.rescan(target)
                // Only now, because this can also drop rows of files whose name starts the same.
                if (oldRow?.path == entry.sourcePath) writer.rescan(entry.sourcePath)
                row = reader.rowsAt(volume, target).singleOrNull()
            }
        } catch (error: Exception) {
            return stuck("$how ${describe(error)}", abandonIfStuck)
        }
        if (row == null) return stuck("$how ROW_MISSING", abandonIfStuck)
        clearQuietly()
        log("recovery finished how=$how")
        return Recovered(Recovery.FINISHED, row)
    }

    private fun cleared(reason: String): Recovered {
        clearQuietly()
        log("recovery cleared reason=$reason")
        return Recovered(Recovery.CLEARED)
    }

    private fun stuck(reason: String, abandon: Boolean): Recovered {
        if (!abandon) {
            log("recovery kept reason=$reason")
            return Recovered(Recovery.KEPT)
        }
        clearQuietly()
        log("recovery abandoned reason=$reason")
        return Recovered(Recovery.ABANDONED)
    }

    private fun clearQuietly() {
        try {
            journal.clear()
        } catch (error: Exception) {
            log("journal not cleared ${describe(error)}")
        }
    }

    private fun started(kind: OperationKind, row: MediaRow, disk: DiskFile) =
        JournalEntry(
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

    internal companion object {
        private const val ANDROID_10 = 29

        /** Rule or class names only: system messages often contain paths. */
        fun describe(error: Throwable): String =
            when (error) {
                is LockRefusal -> "refused rule=${error.rule}"
                is RepairRefusal -> "refused rule=${error.rule}"
                is ResidueRefusal -> "refused rule=${error.rule}"
                is MoveStop -> "reason=${error.reason}"
                else -> "error=${error.javaClass.simpleName}"
            }
    }
}
