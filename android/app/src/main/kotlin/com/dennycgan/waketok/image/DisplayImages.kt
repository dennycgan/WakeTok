package com.dennycgan.waketok.image

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.CancellationSignal
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

internal data class RenderedImage(val file: File, val size: PixelSize)

internal class DisplayImages(context: Context, scope: CoroutineScope) {
    private val app = context.applicationContext
    private val resolver = app.contentResolver
    private val decoder = PhotoDecoder(resolver)
    private val loader = PreviewLoader(app, decoder)
    private val previewSlots = Semaphore(3)
    private val displaySlot = Semaphore(1)
    val files = ImageCaches(scope) { app.cacheDir }

    suspend fun preview(source: PreviewSource, signal: CancellationSignal): RenderedImage =
        previewSlots.withPermit {
            val job = currentCoroutineContext().job
            job.ensureActive()
            val (size, bitmap) = loader.load(source, signal, job)
            try {
                job.ensureActive()
                val file = files.previews.write(".jpg") { bitmap.writeJpeg(it, 80) }
                RenderedImage(file, size)
            } finally {
                bitmap.recycle()
            }
        }

    fun isAnimated(uri: Uri, mimeType: String?, job: Job): Boolean =
        supportsAnimation(mimeType) && decoder.header(uri, job).animated

    suspend fun display(uri: Uri, mimeType: String?, bounds: PixelSize): RenderedImage =
        displaySlot.withPermit {
            val job = currentCoroutineContext().job
            job.ensureActive()
            if (supportsAnimation(mimeType)) {
                val header = decoder.header(uri, job)
                if (header.animated) {
                    val suffix = if (mimeType == "image/gif") ".gif" else ".webp"
                    val file = files.displays.write(suffix) { copyAnimation(uri, it, job) }
                    return@withPermit RenderedImage(file, header.size)
                }
            }
            val (size, bitmap) = decoder.decode(uri, bounds, job)
            try {
                job.ensureActive()
                val file = files.displays.write(".jpg") {
                    bitmap.writeJpeg(it, 90)
                    job.ensureActive()
                    writeCaptureTime(uri, it, job)
                }
                RenderedImage(file, size)
            } finally {
                bitmap.recycle()
            }
        }

    private fun supportsAnimation(mimeType: String?) =
        mimeType == "image/gif" || mimeType == "image/webp"

    private fun Bitmap.writeJpeg(file: File, quality: Int) {
        writingImage {
            file.outputStream().use { output ->
                if (!compress(Bitmap.CompressFormat.JPEG, quality, output)) throw IOException()
            }
        }
    }

    private fun copyAnimation(uri: Uri, file: File, job: Job) {
        val input = resolver.openInputStream(uri) ?: throw FileNotFoundException()
        input.use {
            val output = writingImage { file.outputStream() }
            try {
                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                while (true) {
                    job.ensureActive()
                    val count = input.read(buffer)
                    if (count < 0) break
                    writingImage { output.write(buffer, 0, count) }
                }
            } finally {
                writingImage { output.close() }
            }
        }
    }

    // Edit a separate copy so a failed EXIF rewrite cannot damage the only display JPEG.
    private fun writeCaptureTime(uri: Uri, jpeg: File, job: Job) {
        var copy: File? = null
        try {
            val source = try {
                resolver.openInputStream(uri)?.use { ExifInterface(it) }
            } catch (_: IOException) {
                null
            }
            job.ensureActive()
            val draft = File.createTempFile("exif-", ".jpg", jpeg.parentFile)
            copy = draft
            jpeg.inputStream().use { input -> draft.outputStream().use { input.copyTo(it) } }
            val destination = ExifInterface(draft)
            destination.setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL.toString())
            for (tag in CAPTURE_TAGS) {
                source?.getAttribute(tag)?.let { destination.setAttribute(tag, it) }
            }
            job.ensureActive()
            destination.saveAttributes()
            draft.renameTo(jpeg)
        } catch (_: Exception) {
            job.ensureActive()
            // The JPEG is already upright. Capture metadata is optional.
        } finally {
            copy?.delete()
        }
    }

    private companion object {
        val CAPTURE_TAGS = listOf(
            ExifInterface.TAG_DATETIME_ORIGINAL,
            ExifInterface.TAG_OFFSET_TIME_ORIGINAL,
            ExifInterface.TAG_DATETIME,
        )
    }
}
