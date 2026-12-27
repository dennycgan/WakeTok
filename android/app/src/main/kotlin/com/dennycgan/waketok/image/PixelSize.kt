package com.dennycgan.waketok.image

import kotlin.math.abs
import kotlin.math.roundToInt

internal data class PixelSize(val width: Int, val height: Int) {
    init {
        require(width > 0 && height > 0)
    }

    fun fitInside(bounds: PixelSize): PixelSize {
        if (width <= bounds.width && height <= bounds.height) return this
        val scale = minOf(bounds.width.toDouble() / width, bounds.height.toDouble() / height)
        return PixelSize(
            (width * scale).roundToInt().coerceAtLeast(1),
            (height * scale).roundToInt().coerceAtLeast(1),
        )
    }

    // Allow one pixel of rounding on the short edge at the preview's scale.
    fun matchesPreview(preview: PixelSize): Boolean {
        val difference = abs(width.toLong() * preview.height - height.toLong() * preview.width)
        return difference <= maxOf(width, height)
    }

    companion object {
        val PREVIEW = PixelSize(512, 512)

        fun upright(width: Int?, height: Int?, rotation: Int?): PixelSize? {
            if (width == null || height == null || width <= 0 || height <= 0) return null
            return when (rotation) {
                0, 180 -> PixelSize(width, height)
                90, 270 -> PixelSize(height, width)
                else -> null
            }
        }
    }
}

internal fun previewDimensions(original: PixelSize?, bitmap: PixelSize): PixelSize =
    original?.takeIf { it.matchesPreview(bitmap) } ?: bitmap.fitInside(PixelSize.PREVIEW)
