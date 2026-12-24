package com.dennycgan.waketok

data class FolderId(val volumeName: String, val bucketId: Long) {
    fun encode(): String = "$volumeName:$bucketId"

    companion object {
        fun parse(raw: String): FolderId? {
            val parsed = VolumeAndId.parse(raw) ?: return null
            return FolderId(parsed.first, parsed.second)
        }
    }
}
