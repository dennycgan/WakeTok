package com.dennycgan.waketok.image

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.net.Uri
import java.io.IOException
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive

internal data class PhotoHeader(val size: PixelSize, val animated: Boolean)

// ImageDecoder exposes its oriented size only in the header callback. Stop before pixel allocation.
private class HeaderOnly(val header: PhotoHeader) : RuntimeException(null, null, false, false)

internal class PhotoDecoder(private val resolver: ContentResolver) {
    fun header(uri: Uri, job: Job): PhotoHeader {
        job.ensureActive()
        try {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { _, info, _ ->
                job.ensureActive()
                val animated = (info.mimeType == "image/gif" || info.mimeType == "image/webp") &&
                    info.isAnimated
                throw HeaderOnly(PhotoHeader(PixelSize(info.size.width, info.size.height), animated))
            }.recycle()
        } catch (stop: HeaderOnly) {
            return stop.header
        }
        throw IOException("Missing image header")
    }

    fun decode(uri: Uri, bounds: PixelSize, job: Job): Pair<PixelSize, Bitmap> {
        job.ensureActive()
        lateinit var original: PixelSize
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, info, _ ->
            job.ensureActive()
            original = PixelSize(info.size.width, info.size.height)
            val target = original.fitInside(bounds)
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            decoder.setTargetSize(target.width, target.height)
        }
        return original to bitmap
    }
}
