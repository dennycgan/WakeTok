package com.dennycgan.waketok.library

internal data class VolumeVersionGeneration(
    val volumeName: String,
    val version: String,
    val generation: Long,
)

internal data class VolumeChecksumEntry(
    val volumeName: String,
    val version: String,
    val checksum: Long,
    val itemCount: Long,
)

/**
 * Order-independent 64-bit checksum over media items for API 29 library-state
 * detection. Each item is mixed into a non-zero 64-bit hash and summed modulo
 * 2^64, so row order never changes the result while additions, removals,
 * renames, folder moves, media-type changes or timestamp edits do.
 */
internal class VolumeChecksumAccumulator {
    private var sum: Long = 0L
    private var count: Long = 0L

    fun add(
        volumeName: String,
        id: Long,
        isVideo: Boolean,
        bucketId: Long?,
        displayName: String?,
        timeMs: Long?,
    ) {
        var h = HASH_OFFSET
        h = mixString(h, volumeName)
        h = mixLong(h, id)
        h = mixLong(h, if (isVideo) 2L else 1L)
        h = mixNullableLong(h, bucketId)
        h = mixNullableString(h, displayName)
        h = mixNullableLong(h, timeMs)
        val finalized = finalize64(h)
        sum += if (finalized == 0L) 1L else finalized
        count++
    }

    fun checksum(): Long = finalize64(sum xor finalize64(count))

    fun count(): Long = count

    private companion object {
        const val HASH_OFFSET: Long = -3750763034362895579L // 0xcbf29ce484222325
        const val HASH_PRIME: Long = 1099511628211L // 0x100000001b3

        fun mixLong(seed: Long, value: Long): Long {
            var h = seed
            var v = value
            repeat(8) {
                h = (h xor (v and 0xffL)) * HASH_PRIME
                v = v ushr 8
            }
            return h
        }

        fun mixNullableLong(seed: Long, value: Long?): Long {
            return if (value == null) {
                mixLong(seed, 0L)
            } else {
                mixLong(mixLong(seed, 1L), value)
            }
        }

        fun mixString(seed: Long, value: String): Long {
            var h = mixLong(seed, value.length.toLong())
            for (i in value.indices) {
                val ch = value[i].code.toLong()
                h = (h xor (ch and 0xffL)) * HASH_PRIME
                h = (h xor ((ch ushr 8) and 0xffL)) * HASH_PRIME
            }
            return h
        }

        fun mixNullableString(seed: Long, value: String?): Long {
            return if (value == null) {
                mixLong(seed, 0L)
            } else {
                mixString(mixLong(seed, 1L), value)
            }
        }

        // SplitMix64 avalanche finalizer.
        fun finalize64(value: Long): Long {
            var z = value
            z = (z xor (z ushr 30)) * -4658895280553007687L
            z = (z xor (z ushr 27)) * -7723592293110705685L
            return z xor (z ushr 31)
        }
    }
}

internal fun buildApi30LibraryState(
    entries: List<VolumeVersionGeneration>,
    lostVolumeCount: Long,
): String {
    val body = entries
        .sortedBy { it.volumeName }
        .joinToString(separator = ";") { entry ->
            "${entry.volumeName}|${entry.version}|${entry.generation}"
        }
    return "v30|lost=$lostVolumeCount|$body"
}

internal fun buildApi29LibraryState(
    entries: List<VolumeChecksumEntry>,
    lostVolumeCount: Long,
): String {
    val body = entries
        .sortedBy { it.volumeName }
        .joinToString(separator = ";") { entry ->
            val hex = entry.checksum.toULong().toString(16).padStart(16, '0')
            "${entry.volumeName}|${entry.version}|${entry.itemCount}|$hex"
        }
    return "v29|lost=$lostVolumeCount|$body"
}
