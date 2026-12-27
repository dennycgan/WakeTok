package com.dennycgan.waketok

internal object VolumeAndId {
    fun parse(raw: String): Pair<String, Long>? {
        if (raw.contains('|')) {
            return null
        }
        val separator = raw.lastIndexOf(':')
        if (separator <= 0 || separator == raw.lastIndex) {
            return null
        }
        val volumeName = raw.substring(0, separator)
        if (volumeName.isEmpty()) {
            return null
        }
        val id = raw.substring(separator + 1).toLongOrNull() ?: return null
        return volumeName to id
    }
}
