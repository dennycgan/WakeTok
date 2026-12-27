package com.dennycgan.waketok.image

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.CancellationSignal
import android.os.OperationCanceledException
import android.util.Size
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive

internal data class PreviewSource(
    val uri: Uri,
    val isVideo: Boolean,
    val width: Int?,
    val height: Int?,
    val orientation: Int?,
)

internal class PreviewLoader(private val context: Context, private val decoder: PhotoDecoder) {
    fun load(source: PreviewSource, signal: CancellationSignal, job: Job): Pair<PixelSize, Bitmap> {
        val bounds = PixelSize.PREVIEW
        var bitmap = context.contentResolver.loadThumbnail(source.uri, Size(bounds.width, bounds.height), signal)
        try {
            job.ensureActive()
            val original = if (source.isVideo) {
                videoSize(source, job)
            } else {
                optional(job) { decoder.header(source.uri, job).size }
            } ?: PixelSize.upright(source.width, source.height, source.orientation)

            if (original != null && !original.matchesPreview(bitmap.size())) {
                val replacement = optional(job) {
                    if (source.isVideo) {
                        withVideo(source.uri, job) {
                            val target = original.fitInside(bounds)
                            getScaledFrameAtTime(
                                -1L,
                                MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                                target.width,
                                target.height,
                            )
                        }
                    } else {
                        decoder.decode(source.uri, bounds, job).second
                    }
                }
                if (replacement != null) {
                    bitmap.recycle()
                    bitmap = replacement
                }
            }
            job.ensureActive()
            val actual = bitmap.size()
            val target = actual.fitInside(bounds)
            if (actual != target) {
                val smaller = Bitmap.createScaledBitmap(bitmap, target.width, target.height, true)
                bitmap.recycle()
                bitmap = smaller
            }
            return previewDimensions(original, actual) to bitmap
        } catch (error: Throwable) {
            bitmap.recycle()
            throw error
        }
    }

    private fun Bitmap.size() = PixelSize(width, height)

    private fun videoSize(source: PreviewSource, job: Job): PixelSize? = optional(job) {
        withVideo(source.uri, job) {
            val width = extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
            job.ensureActive()
            val height = extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
            job.ensureActive()
            val angle = extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()
            PixelSize.upright(width, height, angle ?: source.orientation)
                ?: PixelSize.upright(source.width, source.height, angle ?: source.orientation)
        }
    }

    private fun <T> withVideo(uri: Uri, job: Job, read: MediaMetadataRetriever.() -> T): T {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, uri)
            job.ensureActive()
            return retriever.read()
        } finally {
            retriever.release()
        }
    }

    // A usable poster survives missing metadata and failed attempts to get a better frame.
    private inline fun <T> optional(job: Job, read: () -> T): T? {
        job.ensureActive()
        return try {
            read()
        } catch (error: CancellationException) {
            throw error
        } catch (error: OperationCanceledException) {
            throw error
        } catch (_: Exception) {
            job.ensureActive()
            null
        }
    }
}
