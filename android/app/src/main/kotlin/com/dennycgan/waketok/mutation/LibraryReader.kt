package com.dennycgan.waketok.mutation

import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.storage.StorageManager
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import android.webkit.MimeTypeMap
import com.dennycgan.waketok.MediaId
import java.io.File
import java.io.IOException

/** One row of the media library, read just now. */
internal data class MediaRow(
    val id: MediaId,
    val path: String,
    val size: Long?,
    val modifiedSec: Long?,
    val displayName: String?,
    val relativePath: String?,
    val isVideo: Boolean,
    val pending: Boolean,
) {
    /** The name on disk, with its extension. */
    val fileName: String get() = path.substringAfterLast('/')
}

/** What a file is on disk. */
internal data class DiskFile(val inode: Long, val size: Long, val modifiedSec: Long, val modifiedMs: Long)

internal data class MoveTarget(val volume: String, val relativePath: String)

/** The reading half of the lowest layer. Nothing here changes a file or a row. */
internal interface MediaReads {
    val sdkInt: Int

    fun nowSec(): Long

    fun isLegacyStorage(): Boolean

    fun libraryVersion(): String

    fun volumes(): Set<String>

    fun row(id: MediaId): MediaRow?

    fun rowsAt(volume: String, path: String): List<MediaRow>

    /** The file itself. Null when it is missing. Links and folders do not count. */
    fun disk(path: String): DiskFile?

    fun isFolder(path: String): Boolean

    /** The absolute path of the storage root, without a trailing slash, or null. */
    fun rootOf(volume: String): String?

    /** Everything that exists now, including hidden, unpublished and trashed rows. */
    fun lockSnapshot(): LockRecord

    fun canRead(row: MediaRow): Boolean

    fun typeOfExtension(extension: String): String?
}

internal fun MediaReads.facts(row: MediaRow): FileFacts {
    val disk =
        try {
            disk(row.path)
        } catch (_: Exception) {
            null
        }
    return FileFacts(
        id = row.id.id,
        volume = row.id.volumeName,
        path = row.path,
        rowSize = row.size,
        rowModifiedSec = row.modifiedSec,
        diskSize = disk?.size,
        diskModifiedSec = disk?.modifiedSec,
    )
}

/** Reads only. Nothing here changes a file or a row. */
internal class LibraryReader(context: Context) : MediaReads {
    private val app = context.applicationContext
    private val resolver = app.contentResolver

    override val sdkInt: Int get() = Build.VERSION.SDK_INT

    override fun nowSec(): Long = System.currentTimeMillis() / 1000

    override fun isLegacyStorage(): Boolean =
        Build.VERSION.SDK_INT == Build.VERSION_CODES.Q && Environment.isExternalStorageLegacy()

    override fun libraryVersion(): String = MediaStore.getVersion(app)

    override fun volumes(): Set<String> = MediaStore.getExternalVolumeNames(app)

    override fun row(id: MediaId): MediaRow? {
        if (id.volumeName !in volumes()) return null
        return query(id.volumeName, "${MediaStore.MediaColumns._ID}=?", arrayOf(id.id.toString())).firstOrNull()
    }

    @Suppress("DEPRECATION")
    override fun rowsAt(volume: String, path: String): List<MediaRow> =
        query(volume, "${MediaStore.MediaColumns.DATA}=?", arrayOf(path))

    override fun disk(path: String): DiskFile? =
        try {
            val stat = Os.lstat(path)
            if (OsConstants.S_ISREG(stat.st_mode)) stat.toDiskFile() else null
        } catch (error: ErrnoException) {
            if (error.errno == OsConstants.ENOENT || error.errno == OsConstants.ENOTDIR) null else throw error
        }

    override fun isFolder(path: String): Boolean = File(path).isDirectory

    override fun rootOf(volume: String): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            if (volume != MediaStore.VOLUME_EXTERNAL_PRIMARY) return null
            @Suppress("DEPRECATION")
            return Environment.getExternalStorageDirectory().path.trimEnd('/')
        }
        val storage = app.getSystemService(StorageManager::class.java)
        return storage.storageVolumes.firstOrNull { it.mediaStoreVolumeName == volume }?.directory?.path?.trimEnd('/')
    }

    override fun lockSnapshot(): LockRecord {
        val version = libraryVersion()
        val volumes = volumes()
        var maxId = 0L
        var count = 0
        val sizes = HashSet<Long>()
        for (volume in volumes) {
            for (row in query(volume, null, null)) {
                maxId = maxOf(maxId, row.id.id)
                row.size?.let(sizes::add)
                try {
                    disk(row.path)?.let { sizes += it.size }
                } catch (_: ErrnoException) {
                    // The size in the row still counts.
                }
            }
            count += query(volume, MEDIA_ONLY, null).count { !it.pending }
        }
        // Read the clock last. A file that appears meanwhile is then old, not new.
        return LockRecord(maxId, System.currentTimeMillis() / 1000, version, volumes, sizes, count)
    }

    /** Opens the file on disk. Must not use the media library: on Android 10 that can hang. */
    override fun canRead(row: MediaRow): Boolean =
        try {
            File(row.path).inputStream().use { it.read() >= 0 }
        } catch (_: Exception) {
            false
        }

    override fun typeOfExtension(extension: String): String? =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension)

    private fun query(volume: String, selection: String?, args: Array<String>?): List<MediaRow> {
        val files = MediaStore.Files.getContentUri(volume)
        val cursor =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val options =
                    Bundle().apply {
                        putString(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION, selection)
                        putStringArray(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, args)
                        putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
                        putInt(MediaStore.QUERY_ARG_MATCH_TRASHED, MediaStore.MATCH_INCLUDE)
                    }
                resolver.query(files, PROJECTION, options, null)
            } else {
                @Suppress("DEPRECATION")
                resolver.query(MediaStore.setIncludePending(files), PROJECTION, selection, args, null)
            } ?: throw IOException("The media library did not answer")
        return cursor.use {
            val rows = ArrayList<MediaRow>(it.count)
            while (it.moveToNext()) rows += it.toRow(volume)
            rows
        }
    }

    @Suppress("DEPRECATION")
    private fun Cursor.toRow(volume: String): MediaRow {
        fun text(column: String) = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getString(it) }
        fun number(column: String) = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getLong(it) }
        return MediaRow(
            id = MediaId(volume, number(MediaStore.MediaColumns._ID) ?: throw IOException("Row without id")),
            path = text(MediaStore.MediaColumns.DATA).orEmpty(),
            size = number(MediaStore.MediaColumns.SIZE),
            modifiedSec = number(MediaStore.MediaColumns.DATE_MODIFIED),
            displayName = text(MediaStore.MediaColumns.DISPLAY_NAME),
            relativePath = text(MediaStore.MediaColumns.RELATIVE_PATH),
            isVideo =
                number(MediaStore.Files.FileColumns.MEDIA_TYPE) ==
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toLong(),
            pending = number(MediaStore.MediaColumns.IS_PENDING) == 1L,
        )
    }

    companion object {
        private val MEDIA_ONLY =
            "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (" +
                "${MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE},${MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO})"

        @Suppress("DEPRECATION")
        private val PROJECTION =
            arrayOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DATA,
                MediaStore.MediaColumns.SIZE,
                MediaStore.MediaColumns.DATE_MODIFIED,
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.RELATIVE_PATH,
                MediaStore.Files.FileColumns.MEDIA_TYPE,
                MediaStore.MediaColumns.IS_PENDING,
            )

        fun uriOf(id: MediaId, isVideo: Boolean): Uri {
            val collection =
                if (isVideo) {
                    MediaStore.Video.Media.getContentUri(id.volumeName)
                } else {
                    MediaStore.Images.Media.getContentUri(id.volumeName)
                }
            return ContentUris.withAppendedId(collection, id.id)
        }

        fun StructStat.toDiskFile() =
            DiskFile(
                inode = st_ino,
                size = st_size,
                modifiedSec = st_mtim.tv_sec,
                modifiedMs = st_mtim.tv_sec * 1000 + st_mtim.tv_nsec / 1_000_000,
            )
    }
}
