package com.dennycgan.waketok

data class MediaId(val volumeName: String, val id: Long) {
    fun encode(): String = "$volumeName:$id"

    companion object {
        fun parse(raw: String): MediaId? {
            val parsed = VolumeAndId.parse(raw) ?: return null
            return MediaId(parsed.first, parsed.second)
        }
    }
}
