package com.dennycgan.waketok.image

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.CancellationSignal
import android.util.Size
import java.io.ByteArrayOutputStream

class ThumbnailLoader(private val context: Context) {
    fun loadJpeg(uri: Uri, signal: CancellationSignal): ByteArray? {
        return try {
            val bitmap =
                context.contentResolver.loadThumbnail(
                    uri,
                    Size(MAX_EDGE_PX, MAX_EDGE_PX),
                    signal,
                )
            compress(bitmap)
        } catch (_: Exception) {
            null
        }
    }

    private fun compress(bitmap: Bitmap): ByteArray {
        val longest = maxOf(bitmap.width, bitmap.height).coerceAtLeast(1)
        val scaled =
            if (longest > MAX_EDGE_PX) {
                val scale = MAX_EDGE_PX.toFloat() / longest.toFloat()
                Bitmap.createScaledBitmap(
                    bitmap,
                    (bitmap.width * scale).toInt().coerceAtLeast(1),
                    (bitmap.height * scale).toInt().coerceAtLeast(1),
                    true,
                )
            } else {
                bitmap
            }
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
        if (scaled !== bitmap) {
            scaled.recycle()
        }
        bitmap.recycle()
        return out.toByteArray()
    }

    companion object {
        const val MAX_EDGE_PX = 512
        private const val JPEG_QUALITY = 80
    }
}
