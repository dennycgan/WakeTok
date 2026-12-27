package com.dennycgan.waketok.image

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.CancellationSignal
import android.os.OperationCanceledException
import android.util.Size
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit

/**
 * Loads folder cover thumbnails with its own concurrency cap (4) so cover
 * fetches never contend with feed preview or display image queues.
 */
internal class CoverLoader internal constructor(
    private val loadBytes: suspend (Uri?, Int, CancellationSignal?) -> ByteArray?,
) {
    private val slots = Semaphore(MAX_CONCURRENT_COVERS)

    constructor(context: Context) : this(
        loadBytes = createResolverLoader(context.applicationContext),
    )

    suspend fun load(
        uri: Uri?,
        targetSizePx: Long,
        signal: CancellationSignal?,
    ): ByteArray? {
        val sizePx = clampCoverSizePx(targetSizePx)
        return slots.withPermit {
            currentCoroutineContext().ensureActive()
            try {
                loadBytes(uri, sizePx, signal)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (cancelled: OperationCanceledException) {
                throw cancelled
            } catch (unauthorized: SecurityException) {
                throw unauthorized
            } catch (_: Throwable) {
                currentCoroutineContext().ensureActive()
                null
            }
        }
    }

    companion object {
        internal const val MAX_CONCURRENT_COVERS = 4
        private const val COVER_JPEG_QUALITY = 80

        internal fun clampCoverSizePx(targetSizePx: Long): Int {
            return targetSizePx.coerceIn(1L, Int.MAX_VALUE.toLong()).toInt()
        }

        private fun createResolverLoader(
            appContext: Context,
        ): suspend (Uri?, Int, CancellationSignal?) -> ByteArray? {
            val resolver = appContext.contentResolver
            return { uri, sizePx, signal ->
                if (uri == null) {
                    null
                } else {
                    val bitmap = resolver.loadThumbnail(uri, Size(sizePx, sizePx), signal)
                    try {
                        val output = ByteArrayOutputStream()
                        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, COVER_JPEG_QUALITY, output)) {
                            null
                        } else {
                            output.toByteArray()
                        }
                    } finally {
                        bitmap.recycle()
                    }
                }
            }
        }
    }
}
