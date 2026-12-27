package com.dennycgan.waketok.library

import java.util.concurrent.atomic.AtomicLong

internal class NullCursorException(message: String = "Media library query returned null cursor") :
    RuntimeException(message)

internal data class VolumeScanResult<T>(
    val survivingVolumes: List<String>,
    val perVolume: Map<String, T>,
)

/**
 * Coordinates multi-volume queries and handles mid-query disappearance of
 * removable volumes without masking real primary-volume or still-mounted errors.
 */
internal class VolumeScanner(
    private val readVolumes: () -> Set<String>,
    private val onVolumeLost: (Long) -> Unit = {},
) {
    private val lostVolumeCounter = AtomicLong(0L)

    fun lostCount(): Long = lostVolumeCounter.get()

    fun <T> scanVolumes(
        volumes: List<String>,
        queryVolume: (String) -> T,
    ): VolumeScanResult<T> {
        val results = LinkedHashMap<String, T>(volumes.size)
        for (volume in volumes) {
            val value = runForVolume(volume) { queryVolume(volume) }
            if (value.present) {
                @Suppress("UNCHECKED_CAST")
                results[volume] = value.value as T
            }
        }

        // Re-check mounted volumes after scanning so any removable volume that
        // vanished mid-scan has its partial rows stripped and counted.
        val after = readVolumes()
        val surviving = ArrayList<String>(results.size)
        val iterator = results.entries.iterator()
        while (iterator.hasNext()) {
            val entry = iterator.next()
            val volume = entry.key
            if (isRemovableVolume(volume) && volume !in after) {
                iterator.remove()
                recordLostVolume()
            } else {
                surviving += volume
            }
        }
        return VolumeScanResult(survivingVolumes = surviving, perVolume = results)
    }

    /**
     * Runs a single-volume lookup (for exists / details / mediaUri). If a
     * removable volume disappears before or during the query, returns null and
     * advances the lost-volume counter. Primary volume errors or errors on a
     * still-mounted volume always throw.
     */
    fun <T> lookupOnVolume(
        volume: String,
        query: () -> T?,
    ): T? {
        if (volume !in readVolumes()) {
            return null
        }
        val outcome = runForVolume(volume) { query() }
        return if (outcome.present) outcome.value else null
    }

    private data class Outcome<T>(val present: Boolean, val value: T?)

    private fun <T> runForVolume(volume: String, block: () -> T): Outcome<T> {
        return try {
            Outcome(present = true, value = block())
        } catch (error: LibraryUnauthorizedException) {
            throw error
        } catch (_: SecurityException) {
            throw LibraryUnauthorizedException()
        } catch (error: IllegalArgumentException) {
            handleRemovableFailure(volume, error)
        } catch (error: NullCursorException) {
            handleRemovableFailure(volume, error)
        }
    }

    private fun <T> handleRemovableFailure(volume: String, cause: Throwable): Outcome<T> {
        if (isRemovableVolume(volume)) {
            val mountedNow = readVolumes()
            if (volume !in mountedNow) {
                recordLostVolume()
                return Outcome(present = false, value = null)
            }
        }
        throw LibraryQueryException(cause.message ?: "Media library query failed")
    }

    private fun recordLostVolume() {
        val count = lostVolumeCounter.incrementAndGet()
        onVolumeLost(count)
    }
}
