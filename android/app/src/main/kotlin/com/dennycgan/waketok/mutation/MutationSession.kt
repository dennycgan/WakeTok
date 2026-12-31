package com.dennycgan.waketok.mutation

import android.content.Context
import android.util.Log
import com.dennycgan.waketok.FolderId
import com.dennycgan.waketok.MediaId
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * One running move or permanent delete. The screen watches it; the session
 * never holds the screen. Until committed, [abandon] cancels it. Afterwards it
 * runs to its end. [T] is [MoveOutcome] or [DeleteOutcome].
 */
internal class MutationHandle<T> : MoveGate {
    private val state = AtomicInteger(OPEN)
    private val request = CompletableDeferred<WriteConfirmation?>()
    private val answer = CompletableDeferred<Boolean>()
    private val outcome = CompletableDeferred<T>()

    /** The system dialog to show, or null when the operation ended without one. */
    val confirmation: Deferred<WriteConfirmation?> get() = request

    val result: Deferred<T> get() = outcome

    fun allow() {
        if (commit()) answer.complete(true)
    }

    fun deny() {
        abandon()
    }

    /** True when cancelled before commit. False when it had already been committed. */
    fun abandon(): Boolean {
        state.compareAndSet(OPEN, CANCELLED)
        answer.complete(false)
        return state.get() == CANCELLED
    }

    override suspend fun confirm(request: WriteConfirmation): Boolean {
        this.request.complete(request)
        return answer.await()
    }

    override fun commit(): Boolean = state.compareAndSet(OPEN, COMMITTED)

    internal fun finish(value: T) {
        outcome.complete(value)
        request.complete(null)
    }

    private companion object {
        const val OPEN = 0
        const val COMMITTED = 1
        const val CANCELLED = 2
    }
}

internal typealias MoveHandle = MutationHandle<MoveOutcome>

internal typealias DeleteHandle = MutationHandle<DeleteOutcome>

internal class ProcessSingleton<T : Any> {
    @Volatile private var instance: T? = null

    fun get(create: () -> T): T = instance ?: synchronized(this) { instance ?: create().also { instance = it } }
}

/**
 * Moving, recovery and locking for the whole process. There is one instance and
 * one mutex, so a rebuilt screen cannot mistake a running move for an interrupted
 * one. It keeps only the application context; everything else is passed per call.
 */
internal class MutationSession(
    reads: MediaReads,
    writes: MediaWriteCalls,
    recordsDir: File,
    private val worker: CoroutineDispatcher = Dispatchers.IO,
    private val log: (String) -> Unit = { Log.i(TAG, it) },
) {
    private val scope = CoroutineScope(SupervisorJob() + worker)
    private val mutex = Mutex()
    private val inProgress = AtomicBoolean(false)
    private val engine: MutationEngine

    init {
        val records = PrivateRecords(recordsDir)
        val locks = LockStore(records)
        val journal = OperationJournal(records)
        engine = MutationEngine(reads, locks, journal, MediaWriter(reads, writes, locks, journal), log)
    }

    val isBusy: Boolean get() = inProgress.get()

    /** Same as [isBusy]; kept for existing move call sites. */
    val isMoving: Boolean get() = isBusy

    /** Finishes an interrupted move, then sets the lock. Runs in the background and never throws. */
    fun prepare(hasFullAccess: () -> Boolean): Job =
        scope.launch {
            try {
                engine.logStorageMode()
                if (!hasFullAccess() || inProgress.get()) return@launch
                mutex.withLock {
                    // A move that started meanwhile waits for the mutex, so its record is not touched.
                    if (!hasFullAccess()) return@withLock
                    try {
                        engine.finishInterrupted(abandonIfStuck = false)
                    } catch (error: Exception) {
                        log("recovery failed ${MutationEngine.describe(error)}")
                    }
                    engine.ensureLock(hasFullAccess)
                }
            } catch (error: Exception) {
                log("prepare failed ${MutationEngine.describe(error)}")
            }
        }

    suspend fun finishInterrupted(abandonIfStuck: Boolean): Recovery =
        withContext(worker) {
            if (inProgress.get()) return@withContext Recovery.SKIPPED
            if (!mutex.tryLock()) return@withContext Recovery.SKIPPED
            try {
                engine.finishInterrupted(abandonIfStuck)
            } finally {
                mutex.unlock()
            }
        }

    suspend fun ensureLock(hasFullAccess: () -> Boolean) =
        withContext(worker) {
            mutex.withLock { if (hasFullAccess()) engine.ensureLock(hasFullAccess) }
        }

    /** Throws [MoveStop] when the item is not in the library. */
    suspend fun listTargets(id: MediaId?, catalog: MoveCatalog): MoveTargets =
        withContext(worker) { engine.listTargets(id, catalog) }

    /** Starts a move that outlives the caller. [mayWrite] is checked again in the background. */
    fun startMove(id: MediaId?, folder: FolderId?, catalog: MoveCatalog, mayWrite: () -> Boolean): MoveHandle {
        val handle = MoveHandle()
        if (!inProgress.compareAndSet(false, true)) {
            log("move refused reason=BUSY")
            handle.finish(MoveOutcome.Failed(MoveFailure.UNKNOWN))
            return handle
        }
        scope.launch {
            var outcome: MoveOutcome = MoveOutcome.Failed(MoveFailure.UNKNOWN)
            try {
                mutex.withLock {
                    outcome =
                        if (mayWrite()) {
                            engine.move(id, folder, catalog, handle)
                        } else {
                            MoveOutcome.Failed(MoveFailure.UNAUTHORIZED)
                        }
                }
            } catch (error: Exception) {
                log("move failed ${MutationEngine.describe(error)}")
            } finally {
                inProgress.set(false)
                handle.finish(outcome)
            }
        }
        return handle
    }

    /**
     * Starts a permanent delete that outlives the caller. Uses [DeleteHandle]
     * (same gate as a move; result type is [DeleteOutcome]). [mayWrite] is
     * checked again in the background.
     */
    fun startDelete(id: MediaId?, mayWrite: () -> Boolean): DeleteHandle {
        val handle = DeleteHandle()
        if (!inProgress.compareAndSet(false, true)) {
            log("delete refused reason=BUSY")
            handle.finish(DeleteOutcome.Failed(MoveFailure.UNKNOWN))
            return handle
        }
        scope.launch {
            var outcome: DeleteOutcome = DeleteOutcome.Failed(MoveFailure.UNKNOWN)
            try {
                mutex.withLock {
                    outcome =
                        if (mayWrite()) {
                            engine.deleteAsset(id, handle)
                        } else {
                            DeleteOutcome.Failed(MoveFailure.UNAUTHORIZED)
                        }
                }
            } catch (error: Exception) {
                log("delete failed ${MutationEngine.describe(error)}")
            } finally {
                inProgress.set(false)
                handle.finish(outcome)
            }
        }
        return handle
    }

    companion object {
        private const val TAG = "WakeTokMutation"
        private val shared = ProcessSingleton<MutationSession>()

        fun shared(context: Context): MutationSession =
            shared.get {
                val app = context.applicationContext
                MutationSession(LibraryReader(app), SystemMediaWriteCalls(app), File(app.filesDir, "mutation"))
            }
    }
}
