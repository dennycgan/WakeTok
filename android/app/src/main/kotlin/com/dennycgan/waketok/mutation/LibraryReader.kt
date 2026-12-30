package com.dennycgan.waketok.mutation

import android.content.ContentUris
import android.content.Context
import android.database.Cursor
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.os.storage.StorageManager
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import androidx.exifinterface.media.ExifInterface
import com.dennycgan.waketok.MediaId
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest

/** One row of the media library, read just now. */
internal data class MediaRow(
    val id: MediaId,
    val path: String,
    val size: Long?,
    val modifiedSec: Long?,
    val takenMs: Long?,
    val mimeType: String?,
    val displayName: String?,
    val relativePath: String?,
    val isVideo: Boolean,
    val owner: String?,
    val pending: Boolean,
    val favourite: Boolean,
) {
    val folder: String get() = path.substringBeforeLast('/')
}

/** What a file is on disk. */
internal data class DiskFile(val inode: Long, val size: Long, val modifiedSec: Long, val modifiedMs: Long)

internal data class MoveTarget(val volume: String, val relativePath: String)

/** Reads only. Nothing here changes a file or a row. */
internal class LibraryReader(context: Context) {
    private val app = context.applicationContext
    private val resolver = app.contentResolver
    private val hasFavourites = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R

    fun libraryVersion(): String = MediaStore.getVersion(app)

    fun volumes(): Set<String> = MediaStore.getExternalVolumeNames(app)

    fun row(id: MediaId): MediaRow? {
        if (id.volumeName !in volumes()) return null
        return query(id.volumeName, "${MediaStore.MediaColumns._ID}=?", arrayOf(id.id.toString())).firstOrNull()
    }

    @Suppress("DEPRECATION")
    fun rowsAt(volume: String, path: String): List<MediaRow> =
        query(volume, "${MediaStore.MediaColumns.DATA}=?", arrayOf(path))

    fun mediaRows(): List<MediaRow> =
        volumes().sorted().flatMap { query(it, MEDIA_ONLY, null) }.filter { !it.pending }

    /** The file itself. Null when it is missing. Links and folders do not count. */
    fun disk(path: String): DiskFile? =
        try {
            val stat = Os.lstat(path)
            if (OsConstants.S_ISREG(stat.st_mode)) stat.toDiskFile() else null
        } catch (error: ErrnoException) {
            if (error.errno == OsConstants.ENOENT || error.errno == OsConstants.ENOTDIR) null else throw error
        }

    fun facts(row: MediaRow): FileFacts {
        val disk =
            try {
                disk(row.path)
            } catch (_: ErrnoException) {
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

    /** Everything that exists now, including hidden, unpublished and trashed rows. */
    fun lockSnapshot(): LockRecord {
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

    fun uriOf(row: MediaRow): Uri = uriOf(row.id, row.isVideo)

    fun uriOf(id: MediaId, isVideo: Boolean): Uri = ContentUris.withAppendedId(collection(id.volumeName, isVideo), id.id)

    fun collection(volume: String, isVideo: Boolean): Uri =
        if (isVideo) MediaStore.Video.Media.getContentUri(volume) else MediaStore.Images.Media.getContentUri(volume)

    /** The bytes on disk with the location left in. Throws when the system will not give them. */
    fun openOriginal(row: MediaRow): InputStream {
        val uri = MediaStore.setRequireOriginal(uriOf(row))
        val descriptor = resolver.openFileDescriptor(uri, "r") ?: throw IOException("No file")
        return ParcelFileDescriptor.AutoCloseInputStream(descriptor)
    }

    fun openPlain(row: MediaRow): InputStream {
        val descriptor = resolver.openFileDescriptor(uriOf(row), "r") ?: throw IOException("No file")
        return ParcelFileDescriptor.AutoCloseInputStream(descriptor)
    }

    fun rootOf(volume: String): File? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        val storage = app.getSystemService(StorageManager::class.java)
        return storage.storageVolumes.firstOrNull { it.mediaStoreVolumeName == volume }?.directory
    }

    /** An item of the same kind that is already in the target folder. */
    fun sameKindIn(target: MoveTarget, isVideo: Boolean): MediaRow? =
        mediaRows().firstOrNull {
            it.id.volumeName == target.volume && it.isVideo == isVideo &&
                it.relativePath.equals(target.relativePath, ignoreCase = true)
        }

    /** Null when it cannot be read. */
    fun hasLocation(row: MediaRow): Boolean? =
        try {
            if (row.isVideo) {
                val retriever = MediaMetadataRetriever()
                try {
                    (openOriginal(row) as FileInputStream).use { retriever.setDataSource(it.fd) }
                    retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_LOCATION) != null
                } finally {
                    retriever.release()
                }
            } else {
                openOriginal(row).use { ExifInterface(it).latLong != null }
            }
        } catch (_: Exception) {
            null
        }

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
                resolver.query(files, projection(), options, null)
            } else {
                @Suppress("DEPRECATION")
                resolver.query(MediaStore.setIncludePending(files), projection(), selection, args, null)
            } ?: throw IOException("The media library did not answer")
        return cursor.use {
            val rows = ArrayList<MediaRow>(it.count)
            while (it.moveToNext()) rows += it.toRow(volume)
            rows
        }
    }

    @Suppress("DEPRECATION")
    private fun projection(): Array<String> {
        val columns =
            arrayOf(
                MediaStore.MediaColumns._ID,
                MediaStore.MediaColumns.DATA,
                MediaStore.MediaColumns.SIZE,
                MediaStore.MediaColumns.DATE_MODIFIED,
                MediaStore.MediaColumns.DATE_TAKEN,
                MediaStore.MediaColumns.MIME_TYPE,
                MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.RELATIVE_PATH,
                MediaStore.Files.FileColumns.MEDIA_TYPE,
                MediaStore.MediaColumns.OWNER_PACKAGE_NAME,
                MediaStore.MediaColumns.IS_PENDING,
            )
        return if (hasFavourites) columns + MediaStore.MediaColumns.IS_FAVORITE else columns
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
            takenMs = number(MediaStore.MediaColumns.DATE_TAKEN),
            mimeType = text(MediaStore.MediaColumns.MIME_TYPE),
            displayName = text(MediaStore.MediaColumns.DISPLAY_NAME),
            relativePath = text(MediaStore.MediaColumns.RELATIVE_PATH),
            isVideo =
                number(MediaStore.Files.FileColumns.MEDIA_TYPE) ==
                    MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO.toLong(),
            owner = text(MediaStore.MediaColumns.OWNER_PACKAGE_NAME),
            pending = number(MediaStore.MediaColumns.IS_PENDING) == 1L,
            favourite = hasFavourites && number(MediaStore.MediaColumns.IS_FAVORITE) == 1L,
        )
    }

    companion object {
        private val MEDIA_ONLY =
            "${MediaStore.Files.FileColumns.MEDIA_TYPE} IN (" +
                "${MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE},${MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO})"

        fun StructStat.toDiskFile() =
            DiskFile(
                inode = st_ino,
                size = st_size,
                modifiedSec = st_mtim.tv_sec,
                modifiedMs = st_mtim.tv_sec * 1000 + st_mtim.tv_nsec / 1_000_000,
            )

        /** Reads to the end. [onBytes] may throw to stop. */
        fun sha256(input: InputStream, onBytes: (Int) -> Unit = {}): String {
            val digest = MessageDigest.getInstance("SHA-256")
            val buffer = ByteArray(1 shl 18)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
                onBytes(read)
            }
            return digest.digest().toHex()
        }

        fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }
    }
}
