package com.dennycgan.waketok.mutation

import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import java.io.File
import java.io.IOException
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers

internal const val PRIMARY = "external_primary"
internal const val CARD = "1234-abcd"

internal class TestQueue : CoroutineDispatcher() {
    private val tasks = ArrayDeque<Runnable>()

    override fun dispatch(context: CoroutineContext, block: Runnable) {
        tasks.addLast(block)
    }

    fun drain() {
        while (tasks.isNotEmpty()) tasks.removeFirst().run()
    }
}

/** An in-memory media library and disk. */
internal class FakeMedia(override val sdkInt: Int = 30) : MediaReads, MediaWriteCalls, MoveCatalog {
    var now = 1_000L
    var version = "v1"
    var legacy = true
    val mounted = linkedSetOf(PRIMARY)
    val rows = LinkedHashMap<MediaId, MediaRow>()
    val files = LinkedHashMap<String, DiskFile>()
    val folders = LinkedHashMap<FolderId, MoveFolder>()
    val buckets = HashMap<String, FolderId>()
    val missingFolders = HashSet<String>()
    val writes = mutableListOf<String>()
    val logs = mutableListOf<String>()
    var snapshots = 0
    var snapshotFails = false
    var readable = true
    var moveIgnored = false
    var createFails = false
    var renameFails = false
    var rowUpdateFails = false
    var rowUpdateIgnored = false
    var deleteIgnored = false
    /**
     * How [systemDeleteRow] fails after writing "delete". Used for Android 10
     * "system reported an error" settle tests.
     */
    var deleteFailMode = DeleteFailMode.NONE
    /** Removes the row but leaves the file (Android 10 orphan-row case). */
    var deleteLeavesFile = false
    /** Removes the file but leaves the row (row-only remains). */
    var deleteLeavesRow = false
    var rescanWorks = true
    var rescanFails = false
    /** When true, [volumes] throws (settleDelete inspection failure). */
    var volumesFail = false
    var onWrite: (String) -> Unit = {}
    var lastType: String? = null
    private var nextInode = 100L
    private var nextId = 1_000L

    enum class DeleteFailMode {
        NONE,
        /** Throw; leave row and file. */
        LEAVE_ALL,
        /** Remove row and file, then throw. */
        REMOVE_ALL,
        /** Remove row, leave file, then throw. */
        LEAVE_FILE,
    }

    fun root(volume: String = PRIMARY) = if (volume == PRIMARY) "/storage/emulated/0" else "/storage/$volume"

    fun folder(bucket: Long, relative: String?, volume: String = PRIMARY): FolderId {
        val id = FolderId(volume, bucket)
        folders[id] = MoveFolder(id, relative, MediaId(volume, 0))
        buckets["${root(volume)}/${relative.orEmpty().trim('/')}".trimEnd('/')] = id
        return id
    }

    fun add(id: Long, relative: String, name: String = "a$id.jpg", size: Long = 700 + id, video: Boolean = false, volume: String = PRIMARY): MediaId {
        val mediaId = MediaId(volume, id)
        val path = "${root(volume)}/$relative$name"
        files[path] = DiskFile(nextInode++, size, now, now * 1000)
        rows[mediaId] = MediaRow(mediaId, path, size, now, name, relative, video, false)
        return mediaId
    }

    fun pathOf(id: MediaId) = rows.getValue(id).path

    fun session(dir: File, worker: CoroutineDispatcher = Dispatchers.Unconfined) =
        MutationSession(this, this, dir, worker) { logs += it }

    override fun nowSec() = now
    override fun isLegacyStorage() = legacy
    override fun libraryVersion() = version
    override fun volumes(): Set<String> {
        if (volumesFail) throw IOException("volumes")
        return mounted
    }

    override fun row(id: MediaId) = rows[id]
    override fun rowsAt(volume: String, path: String) = rows.values.filter { it.id.volumeName == volume && it.path == path }
    override fun disk(path: String) = files[path]
    override fun isFolder(path: String) = path in buckets && path !in missingFolders
    override fun rootOf(volume: String) = root(volume)
    override fun canRead(row: MediaRow) = readable && row.path in files
    override fun typeOfExtension(extension: String) = mapOf("jpg" to "image/jpeg", "avi" to "video/x-msvideo")[extension]

    override fun lockSnapshot(): LockRecord {
        snapshots++
        if (snapshotFails) throw IOException("/storage/secret")
        return LockRecord(rows.keys.maxOfOrNull { it.id } ?: 0, now, version, mounted.toSet(), rows.values.mapNotNull { it.size }.toSet(), rows.size)
    }

    override fun source(id: MediaId): MoveSource? =
        rows[id]?.let { MoveSource(id, it.isVideo, buckets[it.path.substringBeforeLast('/')], it.relativePath) }

    override fun folders(): List<MoveFolder> = folders.values.toList()

    private fun wrote(what: String) {
        writes += what
        onWrite(what)
    }

    private fun rowAt(row: MediaRow, path: String): MediaRow {
        val relative = path.removePrefix(root(row.id.volumeName) + "/").substringBeforeLast('/') + "/"
        return row.copy(path = path, relativePath = relative, displayName = path.substringAfterLast('/'))
    }

    override fun systemWriteRequest(row: MediaRow): WriteConfirmation {
        wrote("request")
        return WriteConfirmation(null)
    }

    override fun systemDeleteRequest(row: MediaRow): WriteConfirmation {
        wrote("deleteRequest")
        return WriteConfirmation(null)
    }

    override fun systemDeleteRow(row: MediaRow): Int {
        wrote("delete")
        when (deleteFailMode) {
            DeleteFailMode.LEAVE_ALL -> throw IOException(row.path)
            DeleteFailMode.REMOVE_ALL -> {
                rows.remove(row.id)
                files.remove(row.path)
                throw IOException(row.path)
            }
            DeleteFailMode.LEAVE_FILE -> {
                rows.remove(row.id)
                throw IOException(row.path)
            }
            DeleteFailMode.NONE -> Unit
        }
        if (deleteIgnored) return 1
        if (!deleteLeavesRow) rows.remove(row.id)
        if (!deleteLeavesFile) files.remove(row.path)
        return 1
    }

    /** Simulates Android 11 system delete after the user taps Allow. */
    fun simulateSystemDeleted(id: MediaId) {
        val row = rows.remove(id) ?: return
        files.remove(row.path)
    }

    override fun systemMoveRow(row: MediaRow, relativePath: String, mimeType: String?): Int {
        wrote("move")
        lastType = mimeType
        if (moveIgnored) return 1
        var attempt = 0
        var target: String
        do {
            target = "${root(row.id.volumeName)}/$relativePath${MediaWriter.numbered(row.fileName, attempt++)}"
        } while (target in files)
        files[target] = files.remove(row.path)!!
        rows[row.id] = rowAt(row, target)
        return 1
    }

    override fun systemSetRowPath(id: MediaId, isVideo: Boolean, path: String): Int {
        wrote("row")
        if (rowUpdateFails) throw IOException(path)
        if (rowUpdateIgnored) return 0
        rows[id] = rowAt(rows.getValue(id), path)
        return 1
    }

    override fun systemCreateEmptyFile(path: String): Long? {
        wrote("create")
        if (createFails) throw IOException(path)
        if (path in files) return null
        val inode = nextInode++
        files[path] = DiskFile(inode, 0, now, now * 1000)
        return inode
    }

    override fun systemRename(from: String, to: String) {
        wrote("rename")
        if (renameFails) throw IOException(from)
        files[to] = files.remove(from)!!
    }

    override fun systemRemovePlaceholder(path: String) {
        wrote("remove")
        files.remove(path)
    }

    override suspend fun systemRescan(path: String) {
        wrote("rescan:$path")
        if (rescanFails) throw IOException(path)
        if (!rescanWorks) return
        val file = files[path]
        val existing = rows.values.filter { it.path == path }
        if (file == null) {
            existing.forEach { rows.remove(it.id) }
        } else if (existing.isEmpty()) {
            val id = MediaId(PRIMARY, nextId++)
            rows[id] = rowAt(MediaRow(id, path, file.size, file.modifiedSec, null, null, false, false), path)
        }
    }
}
