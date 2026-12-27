package com.dennycgan.waketok.image

import java.io.File
import java.io.IOException
import java.util.concurrent.Executor
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

internal class ImageStorageException(cause: Throwable? = null) : IOException(cause)

internal inline fun <T> writingImage(block: () -> T): T =
    try {
        block()
    } catch (error: IOException) {
        throw ImageStorageException(error)
    } catch (error: SecurityException) {
        throw ImageStorageException(error)
    }

internal class ImageCaches(
    scope: CoroutineScope,
    deletion: Executor = Dispatchers.IO.asExecutor(),
    cacheDir: () -> File,
) {
    // Finish both cleanup attempts before either layer writes. Stale entries are never published.
    private val cleanup = scope.launch(Dispatchers.IO) {
        for (name in listOf(PREVIEWS, DISPLAYS)) {
            val stale = bestEffort { File(cacheDir(), name).listFiles() } ?: continue
            for (file in stale) {
                ensureActive()
                bestEffort { file.delete() }
            }
        }
    }

    val previews = ImageFiles(cleanup, 3, deletion) { File(cacheDir(), PREVIEWS) }
    val displays = ImageFiles(cleanup, 2, deletion) { File(cacheDir(), DISPLAYS) }

    private companion object {
        const val PREVIEWS = "previews"
        const val DISPLAYS = "display-images"
    }
}

private inline fun <T> bestEffort(block: () -> T): T? =
    try {
        block()
    } catch (_: IOException) {
        null
    } catch (_: SecurityException) {
        null
    }

/** Only published files count towards capacity. The host owns the index on the main thread. */
internal class ImageFiles(
    private val cleanup: Job,
    private val capacity: Int,
    private val deletion: Executor,
    private val directory: () -> File,
) {
    private val published = linkedMapOf<String, File>()

    // Runs on the worker. Every attempt owns a different path, even on a retry.
    suspend fun write(suffix: String, encode: (File) -> Unit): File {
        cleanup.join()
        val file = writingImage {
            val folder = directory()
            // Another worker may recreate the directory between isDirectory and mkdirs.
            if (!folder.isDirectory && !folder.mkdirs() && !folder.isDirectory) throw IOException()
            File.createTempFile("image-", suffix, folder)
        }
        try {
            encode(file)
            currentCoroutineContext().ensureActive()
            return file
        } catch (error: Throwable) {
            bestEffort { file.delete() }
            throw error
        }
    }

    fun publish(id: String, file: File) {
        release(id)
        published[id] = file
        if (published.size > capacity) release(published.keys.first())
    }

    fun release(id: String) {
        published.remove(id)?.let(::discard)
    }

    fun discard(file: File) {
        deletion.execute { bestEffort { file.delete() } }
    }
}
