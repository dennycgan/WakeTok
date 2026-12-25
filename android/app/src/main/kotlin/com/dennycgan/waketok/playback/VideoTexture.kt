package com.dennycgan.waketok.playback

import android.os.Build
import android.view.Surface
import io.flutter.view.TextureRegistry

internal class VideoTexture private constructor(
    val id: Long, val surface: Surface, val rotates: Boolean, val release: () -> Unit,
) {
    companion object {
        fun create(registry: TextureRegistry): VideoTexture {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val entry = registry.createSurfaceProducer(TextureRegistry.SurfaceLifecycle.manual)
                try {
                    return VideoTexture(entry.id(), entry.surface, entry.handlesCropAndRotation(), entry::release)
                } catch (error: RuntimeException) {
                    entry.release()
                    throw error
                }
            }
            val entry = registry.createSurfaceTexture()
            val surface = try {
                Surface(entry.surfaceTexture())
            } catch (error: RuntimeException) {
                entry.release()
                throw error
            }
            return VideoTexture(entry.id(), surface, true) {
                surface.release()
                entry.release()
            }
        }
    }
}
