package com.dennycgan.waketok.image

import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class CoverLoaderTest {
    @Test
    fun capsConcurrentCoverLoadsAtFour() {
        val pool = Executors.newFixedThreadPool(6)
        val dispatcher = pool.asCoroutineDispatcher()
        val active = AtomicInteger(0)
        val maxObserved = AtomicInteger(0)
        val fourEntered = CountDownLatch(4)
        val releaseFirstWave = CountDownLatch(1)
        val loader =
            CoverLoader { _, sizePx, _ ->
                val now = active.incrementAndGet()
                maxObserved.accumulateAndGet(now, ::maxOf)
                fourEntered.countDown()
                releaseFirstWave.await(5, TimeUnit.SECONDS)
                active.decrementAndGet()
                byteArrayOf(sizePx.toByte())
            }

        try {
            val results =
                runBlocking {
                    val jobs =
                        (1..6).map { index ->
                            async(dispatcher) {
                                loader.load(null, index.toLong(), null)
                            }
                        }
                    assertTrue(fourEntered.await(5, TimeUnit.SECONDS))
                    // Give the remaining 2 tasks a brief moment to prove they stay queued.
                    Thread.sleep(50)
                    assertEquals(4, maxObserved.get())
                    releaseFirstWave.countDown()
                    jobs.awaitAll()
                }
            assertEquals(6, results.size)
            assertEquals(4, maxObserved.get())
            results.forEachIndexed { index, bytes ->
                assertArrayEquals(byteArrayOf((index + 1).toByte()), bytes)
            }
        } finally {
            dispatcher.close()
            pool.shutdownNow()
        }
    }

    @Test
    fun returnsNullOnReadFailureAndRethrowsSecurityOrCancellation() = runBlocking {
        val ioFailure = CoverLoader { _, _, _ -> throw IOException("corrupt") }
        assertNull(ioFailure.load(null, 128L, null))

        var seenSize = -1
        val zeroSize =
            CoverLoader { _, sizePx, _ ->
                seenSize = sizePx
                null
            }
        assertNull(zeroSize.load(null, 0L, null))
        assertEquals(1, seenSize)

        val denied = CoverLoader { _, _, _ -> throw SecurityException("denied") }
        try {
            denied.load(null, 128L, null)
            fail("Expected SecurityException")
        } catch (_: SecurityException) {
            // Expected
        }

        val cancelled = CoverLoader { _, _, _ -> throw CancellationException("cancelled") }
        try {
            cancelled.load(null, 128L, null)
            fail("Expected CancellationException")
        } catch (_: CancellationException) {
            // Expected
        }
    }
}
