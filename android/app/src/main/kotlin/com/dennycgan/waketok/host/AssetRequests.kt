package com.dennycgan.waketok.host

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** One instance per API method. All ownership changes and replies run on the host thread. */
internal class AssetRequests<T : Any>(
    private val scope: CoroutineScope,
    private val worker: CoroutineDispatcher = Dispatchers.IO,
    private val replaceSameAsset: Boolean = true,
    private val publish: (String, T) -> Unit = { _, _ -> },
    private val discard: (T) -> Unit = {},
) {
    private class Pending<T>(val reply: (Result<T>) -> Unit, val stop: () -> Unit) {
        var job: Job? = null
    }

    // Images are addressed by asset ID. Each independent read owns its own slot until teardown.
    private val pending = mutableMapOf<Any, Pending<T>>()

    fun start(
        id: String,
        reply: (Result<T>) -> Unit,
        stop: () -> Unit,
        read: suspend () -> T,
    ) {
        val request = Pending(reply, stop)
        val key: Any = if (replaceSameAsset) id else request
        val previous = pending.put(key, request)
        previous?.cancel()
        if (pending[key] !== request) return

        request.job = scope.launch(start = CoroutineStart.UNDISPATCHED) {
            // Keep the worker result even if withContext drops it on the way back to main.
            var produced: T? = null
            val result: Result<T> = try {
                Result.success(withContext(worker) { read().also { produced = it } })
            } catch (error: Throwable) {
                Result.failure(mapAssetFailure(error))
            }
            if (pending[key] !== request) {
                produced?.let(discard)
                return@launch
            }
            pending.remove(key)
            if (result.isSuccess) {
                publish(id, result.getOrThrow())
            } else {
                produced?.let(discard)
            }
            reply(result)
        }
    }

    fun cancel(id: String) {
        pending.remove(id)?.cancel()
    }

    fun cancelAll() {
        val requests = pending.values.toList()
        pending.clear()
        requests.forEach { it.cancel() }
    }

    private fun Pending<T>.cancel() {
        job?.cancel()
        stop()
        reply(Result.failure(mapAssetFailure(CancellationException())))
    }
}
