package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration

/** One cache entry: the state for one key, its observers and its running fetch. */
public class Query<T : Any> internal constructor(
    private val client: QueryClient,
    /** The key of this entry. */
    public val queryKey: QueryKey,
    options: ResolvedQueryOptions<T>,
) {
    private class FetchRun<T>(val job: Job, val deferred: CompletableDeferred<T>)

    private val lock = Any()
    private var gcTime: Duration = options.gcTime
    private val observers = mutableListOf<QueryObserver<T, *>>()
    private var current: FetchRun<T>? = null
    private var generation = 0L
    private var gcJob: Job? = null
    private var removed = false

    internal var options: ResolvedQueryOptions<T> = options
        private set

    private val mutableState = MutableStateFlow(initialStateOf(options))

    /** The cached state; every write is visible here (SPEC B03). */
    public val state: StateFlow<QueryState<T>> = mutableState.asStateFlow()

    /** Number of observers (active or disabled). */
    public val observerCount: Int get() = synchronized(lock) { observers.size }

    /** True when at least one enabled observer watches this query. */
    public fun isActive(): Boolean = synchronized(lock) { observers.any { it.isEnabled } }

    /** True when it has observers and all of them are disabled. */
    public fun isDisabled(): Boolean = synchronized(lock) { observers.isNotEmpty() && observers.none { it.isEnabled } }

    /** Stale for any observer's `staleTime`, or for the last options when unobserved (SPEC B08). */
    public fun isStale(): Boolean {
        val snapshot = synchronized(lock) { observers.toList() }
        val now = client.clock.now()
        if (snapshot.isEmpty()) return isStaleByTime(state.value, options.staleTime, now)
        return snapshot.any { isStaleByTime(state.value, it.staleTime, now) }
    }

    internal val isFetchRunning: Boolean get() = synchronized(lock) { current != null }

    internal fun observersSnapshot(): List<QueryObserver<T, *>> = synchronized(lock) { observers.toList() }

    private fun initialStateOf(options: ResolvedQueryOptions<T>): QueryState<T> {
        val initial = options.initialData ?: return QueryState()
        return QueryState(
            data = initial,
            dataUpdatedAt = options.initialDataUpdatedAt ?: client.clock.now(),
            status = QueryStatus.Success,
        )
    }

    private fun setOptionsLocked(newOptions: ResolvedQueryOptions<T>) {
        options = newOptions
        if (newOptions.gcTime > gcTime) gcTime = newOptions.gcTime
        // initialData fills a query that has none (SPEC §4), not only at creation.
        val s = mutableState.value
        if (s.data == null && s.status == QueryStatus.Pending && current == null && newOptions.initialData != null) {
            mutableState.value = initialStateOf(newOptions)
        }
    }

    internal fun updateOptions(newOptions: ResolvedQueryOptions<T>) {
        write { setOptionsLocked(newOptions) }
    }

    /** Runs [block] under the lock, then tells observers and the client. */
    private inline fun <R> write(block: () -> R): R {
        val result = synchronized(lock, block)
        notifyObservers()
        return result
    }

    private fun notifyObservers() {
        observersSnapshot().forEach { it.onQueryUpdate() }
        client.notifyChange()
    }

    /** Applies [reducer] only if fetch [gen] is still the current one. */
    private fun updateFetch(gen: Long, reducer: (QueryState<T>) -> QueryState<T>): Boolean = write {
        if (gen != generation) return@write false
        mutableState.value = reducer(mutableState.value)
        true
    }

    // ---- observers and garbage collection ----

    internal fun addObserver(observer: QueryObserver<T, *>, newOptions: ResolvedQueryOptions<T>) {
        write {
            if (observer !in observers) observers += observer
            gcJob?.cancel()
            gcJob = null
            setOptionsLocked(newOptions)
        }
    }

    internal fun removeObserver(observer: QueryObserver<T, *>) {
        write { observers.remove(observer) }
        scheduleGc()
    }

    internal fun scheduleGc() {
        synchronized(lock) {
            gcJob?.cancel()
            gcJob = null
            if (observers.isNotEmpty() || removed || gcTime.isInfinite()) return
            val delayMs = gcTime.inWholeMilliseconds
            gcJob = client.scope.launch {
                client.clock.sleep(delayMs)
                // A running fetch finishes first (B15); it reschedules collection when it ends.
                val collect = synchronized(lock) { observers.isEmpty() && current == null && !removed }
                if (collect) client.removeQuery(this@Query)
            }
        }
    }

    // ---- fetching ----

    /**
     * Starts a fetch, or joins the running one (B02). With [cancelRefetch] a running fetch is cancelled and a new
     * one starts; callers of the old fetch get the new result (B17).
     */
    internal fun fetch(
        newOptions: ResolvedQueryOptions<T>? = null,
        cancelRefetch: Boolean = false,
        direction: FetchDirection? = null,
    ): Deferred<T> {
        var toStart: Job? = null
        val deferred = write {
            if (newOptions != null) setOptionsLocked(newOptions)
            val running = current
            if (running != null && !cancelRefetch) return@write running.deferred
            running?.job?.cancel()
            val deferred = running?.deferred ?: CompletableDeferred()
            val gen = ++generation
            val opts = options
            val prev = mutableState.value
            mutableState.value = prev.copy(
                fetchStatus = if (client.canFetch(opts.networkMode)) FetchStatus.Fetching else FetchStatus.Paused,
                failureCount = 0,
                failureReason = null,
                fetchDirection = direction,
                error = if (prev.data == null) null else prev.error,
                status = if (prev.data == null) QueryStatus.Pending else prev.status,
            )
            val job = client.scope.launch(start = CoroutineStart.LAZY) { execute(gen, opts, direction, deferred) }
            current = FetchRun(job, deferred)
            gcJob?.cancel()
            gcJob = null
            toStart = job
            deferred
        }
        toStart?.start()
        return deferred
    }

    private suspend fun execute(
        gen: Long,
        opts: ResolvedQueryOptions<T>,
        direction: FetchDirection?,
        deferred: CompletableDeferred<T>,
    ) {
        try {
            val data = runWithRetry(
                clock = client.clock,
                retry = opts.retry,
                retryDelay = opts.retryDelay,
                canRun = { client.canFetch(opts.networkMode) },
                awaitContinue = { client.onlineManager.flow.first { it } },
                onPause = { updateFetch(gen) { it.copy(fetchStatus = FetchStatus.Paused) } },
                onContinue = { updateFetch(gen) { it.copy(fetchStatus = FetchStatus.Fetching) } },
                onFail = { count, error -> updateFetch(gen) { it.copy(failureCount = count, failureReason = error) } },
            ) {
                opts.queryFn(QueryFunctionContext(queryKey, direction, mutableState.value.data))
            }
            val now = client.clock.now()
            val won = finish(gen) {
                it.copy(
                    data = data,
                    dataUpdatedAt = now,
                    dataUpdateCount = it.dataUpdateCount + 1,
                    error = null,
                    status = QueryStatus.Success,
                    fetchStatus = FetchStatus.Idle,
                    isInvalidated = false,
                    failureCount = 0,
                    failureReason = null,
                )
            }
            if (won) deferred.complete(data)
        } catch (e: CancellationException) {
            // Cancelled by cancel()/restart (already handled) or by the client scope ending.
            if (finish(gen) { revertedState(it) }) deferred.completeExceptionally(e)
            throw e
        } catch (e: Throwable) {
            val now = client.clock.now()
            val won = finish(gen) {
                it.copy(
                    error = e,
                    errorUpdatedAt = now,
                    errorUpdateCount = it.errorUpdateCount + 1,
                    status = QueryStatus.Error,
                    fetchStatus = FetchStatus.Idle,
                )
            }
            if (won) deferred.completeExceptionally(e)
        } finally {
            scheduleGc()
        }
    }

    private fun finish(gen: Long, reducer: (QueryState<T>) -> QueryState<T>): Boolean = write {
        if (gen != generation) return@write false
        current = null
        mutableState.value = reducer(mutableState.value)
        true
    }

    /** SPEC B16: data kept and success, or pending without data; idle; no error. */
    private fun revertedState(s: QueryState<T>): QueryState<T> = s.copy(
        fetchStatus = FetchStatus.Idle,
        status = if (s.data != null) QueryStatus.Success else QueryStatus.Pending,
        error = null,
        failureCount = 0,
        failureReason = null,
    )

    /** Cancels the running fetch, if any (B16). Callers waiting on it get a [CancellationException]. */
    internal fun cancel() {
        var run: FetchRun<T>? = null
        write {
            run = current ?: return@write
            generation++
            current = null
            mutableState.value = revertedState(mutableState.value)
        }
        run?.let {
            it.job.cancel()
            it.deferred.completeExceptionally(CancellationException("Query $queryKey was cancelled"))
        }
        if (run != null) scheduleGc()
    }

    // ---- writes from the client ----

    internal fun setData(data: T, updatedAt: Long) = write {
        val s = mutableState.value
        mutableState.value = s.copy(
            data = data,
            dataUpdatedAt = updatedAt,
            dataUpdateCount = s.dataUpdateCount + 1,
            error = null,
            status = QueryStatus.Success,
            isInvalidated = false,
        )
    }

    internal fun invalidate() = write {
        val s = mutableState.value
        if (!s.isInvalidated) mutableState.value = s.copy(isInvalidated = true)
    }

    internal fun reset() {
        cancel()
        write { mutableState.value = initialStateOf(options) }
    }

    /** Called by the cache on removal: cancels and moves observers to a fresh entry (B29). */
    internal fun destroy() {
        cancel()
        val snapshot = synchronized(lock) {
            removed = true
            gcJob?.cancel()
            gcJob = null
            observers.toList()
        }
        snapshot.forEach { it.onQueryRemoved(this) }
    }

    override fun toString(): String = "Query($queryKey)"
}
