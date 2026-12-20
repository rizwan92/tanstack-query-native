package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration

/** One cache entry: the state for one key, its observers and its running fetch. */
public class Query<T : Any> internal constructor(
    internal val client: QueryClient,
    /** The key of this entry. */
    public val queryKey: QueryKey,
    options: ResolvedQueryOptions<T>,
    /** W5-02: the hydrated state to start from instead of the initial state. */
    initialState: QueryState<T>? = null,
    /** W5-02: a hydrated infinite query stays infinite before any infinite options reach it. */
    infinite: Boolean = false,
) {
    /** The cache id of this entry, from `queryKeyHashFn` (default [hashQueryKey]) (W2-14). */
    public val queryHash: String = options.queryHash

    private class FetchRun<T>(val deferred: CompletableDeferred<T>, val cancelOnUnsubscribe: Boolean, owner: Query<*>) {
        lateinit var job: Job
        val scratch = FetchScratch(owner)

        /** D20: the last observer left; no further retry starts. A joining caller clears it again (D31). */
        @Volatile
        var retryStopped = false
    }

    private val lock = Any()
    private var gcTime: Duration = options.gcTime
    private val observers = mutableListOf<QueryObserver<T, *>>()
    private var current: FetchRun<T>? = null
    private var generation = 0L
    private var gcJob: Job? = null
    private var removed = false

    internal var options: ResolvedQueryOptions<T> = options
        private set

    private val mutableState = MutableStateFlow(initialState ?: initialStateOf(options))

    @Volatile
    private var infinite: Boolean = infinite || options.isInfinite

    /**
     * [QueryType.Infinite] once infinite-query options reached this query or it was hydrated as one (W5-02). It stays
     * infinite after later plain options.
     */
    public val queryType: QueryType get() = if (infinite) QueryType.Infinite else QueryType.Query

    /** The `meta` of the latest options given to this query (W2-06). */
    public val meta: QueryMeta? get() = synchronized(lock) { options.meta }

    /** The cached state; every write is visible here (SPEC B03). */
    public val state: StateFlow<QueryState<T>> = mutableState.asStateFlow()

    /** Number of observers (active or disabled). */
    public val observerCount: Int get() = synchronized(lock) { observers.size }

    /** True when at least one enabled observer watches this query. */
    public fun isActive(): Boolean = synchronized(lock) { observers.any { it.isEnabled } }

    /**
     * True when it has observers and all of them are disabled, or when it has none and never fetched (no data or
     * error was ever written). Disabled queries are skipped by refetches (D24).
     */
    public fun isDisabled(): Boolean = synchronized(lock) {
        if (observers.isNotEmpty()) {
            observers.none { it.isEnabled }
        } else {
            val s = mutableState.value
            s.dataUpdateCount + s.errorUpdateCount == 0
        }
    }

    /**
     * With observers: stale for any enabled observer's `staleTime` (a disabled observer is never stale, D27).
     * Without observers: stale only when it has no data or is invalidated (D32).
     */
    public fun isStale(): Boolean {
        val snapshot = synchronized(lock) { observers.toList() }
        val now = client.clock.now()
        if (snapshot.isEmpty()) return state.value.let { it.data == null || it.isInvalidated }
        return snapshot.any { it.isEnabled && isStaleByTime(state.value, it.staleTimeFor(this), now) }
    }

    /**
     * W2-01: an observer has [StaleTime.Static] and the query has data without an error. `refetchQueries` (and so
     * invalidation and reset) skips such a query.
     */
    internal fun isStaticWithData(): Boolean {
        val s = state.value
        if (s.data == null || s.status == QueryStatus.Error) return false
        return observersSnapshot().any { it.staleTimeFor(this) is StaleTime.Static }
    }

    /** The largest `gcTime` this query has been given (D07). */
    internal val currentGcTime: Duration get() = synchronized(lock) { gcTime }

    internal val hasGcScheduled: Boolean get() = synchronized(lock) { gcJob?.isActive == true }

    internal val isFetchRunning: Boolean get() = synchronized(lock) { current != null }

    internal fun observersSnapshot(): List<QueryObserver<T, *>> = synchronized(lock) { observers.toList() }

    private fun initialStateOf(options: ResolvedQueryOptions<T>): QueryState<T> {
        val initial = options.initialDataValue() ?: return QueryState()
        return QueryState(
            data = initial,
            dataUpdatedAt = options.initialDataUpdatedAtValue() ?: client.clock.now(),
            status = QueryStatus.Success,
        )
    }

    private fun setOptionsLocked(newOptions: ResolvedQueryOptions<T>) {
        options = newOptions
        if (newOptions.isInfinite) infinite = true
        if (newOptions.gcTime > gcTime) gcTime = newOptions.gcTime
        // initialData fills any query that has no data, even while a fetch runs (D11). It is not a data update:
        // dataUpdateCount stays as it is, and a running fetch keeps its fetchStatus.
        val s = mutableState.value
        val initial = if (s.data == null) newOptions.initialDataValue() else null
        if (initial != null) {
            mutableState.value = s.copy(
                data = initial,
                dataUpdatedAt = newOptions.initialDataUpdatedAtValue() ?: client.clock.now(),
                error = null,
                isInvalidated = false,
                status = QueryStatus.Success,
            )
        }
    }

    internal fun updateOptions(newOptions: ResolvedQueryOptions<T>) {
        write(null) { setOptionsLocked(newOptions) }
    }

    /**
     * Runs [block] under the lock, then tells observers, the client and, for an [action], the cache listeners
     * ([QueryCacheEvent.Updated], W3-02), all in one notify batch.
     */
    private inline fun <R> write(action: QueryAction?, block: () -> R): R {
        val result = synchronized(lock, block)
        notifyObservers(action)
        return result
    }

    private fun notifyObservers(action: QueryAction?) {
        client.notifyManager.batch {
            observersSnapshot().forEach { it.onQueryUpdate() }
            if (action != null) client.queryCache.notify(QueryCacheEvent.Updated(this, action))
            client.notifyChange()
        }
    }

    /** Applies [reducer] only if fetch [gen] is still the current one. */
    private fun updateFetch(gen: Long, action: QueryAction, reducer: (QueryState<T>) -> QueryState<T>): Boolean = write(action) {
        if (gen != generation) return@write false
        mutableState.value = reducer(mutableState.value)
        true
    }

    /**
     * W6-01: applies [reducer] only while the fetch that owns [scratch] is the current one, so a cancelled or
     * replaced stream never writes. Returns false when that fetch is no longer current.
     */
    internal fun updateIfCurrent(scratch: FetchScratch, action: QueryAction, reducer: (QueryState<T>) -> QueryState<T>): Boolean =
        write(action) {
            if (current?.scratch !== scratch) return@write false
            mutableState.value = reducer(mutableState.value)
            true
        }

    // ---- observers and garbage collection ----

    internal fun addObserver(observer: QueryObserver<T, *>, newOptions: ResolvedQueryOptions<T>) {
        val added = write(null) {
            val isNew = observer !in observers
            if (isNew) observers += observer
            gcJob?.cancel()
            gcJob = null
            setOptionsLocked(newOptions)
            isNew
        }
        if (added) client.queryCache.notify(QueryCacheEvent.ObserverAdded(this, observer))
    }

    internal fun removeObserver(observer: QueryObserver<T, *>) {
        var cancelRun = false
        val removedIt = synchronized(lock) {
            val removedNow = observers.remove(observer)
            val run = current
            if (removedNow && observers.isEmpty() && run != null) {
                // D20: leaving stops retries; opt-in cancelOnUnsubscribe cancels the running attempt too.
                if (run.cancelOnUnsubscribe) cancelRun = true else run.retryStopped = true
            }
            removedNow
        }
        if (!removedIt) return
        notifyObservers(null)
        client.queryCache.notify(QueryCacheEvent.ObserverRemoved(this, observer))
        if (cancelRun) cancel()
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
                if (collect) client.queryCache.remove(this@Query)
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
        var started = false
        val deferred = synchronized(lock) {
            if (newOptions != null) setOptionsLocked(newOptions)
            val running = current
            if (running != null && !cancelRefetch) {
                running.retryStopped = false // D31: a joining caller wants the result, so retries continue
                return@synchronized running.deferred
            }
            running?.job?.cancel()
            val deferred = running?.deferred ?: CompletableDeferred()
            val gen = ++generation
            val opts = options
            val prev = mutableState.value
            mutableState.value = prev.copy(
                fetchStatus = if (client.canStart(opts.networkMode)) FetchStatus.Fetching else FetchStatus.Paused,
                failureCount = 0,
                failureReason = null,
                fetchDirection = direction,
                error = if (prev.data == null) null else prev.error,
                status = if (prev.data == null) QueryStatus.Pending else prev.status,
            )
            val run = FetchRun(deferred, opts.cancelOnUnsubscribe, this)
            val job = client.scope.launch(start = CoroutineStart.LAZY) { execute(gen, opts, direction, run) }
            run.job = job
            current = run
            gcJob?.cancel()
            gcJob = null
            toStart = job
            started = true
            deferred
        }
        notifyObservers(if (started) QueryAction.Fetch else null)
        toStart?.start()
        return deferred
    }

    private suspend fun execute(
        gen: Long,
        opts: ResolvedQueryOptions<T>,
        direction: FetchDirection?,
        run: FetchRun<T>,
    ) {
        val deferred = run.deferred
        try {
            val data = runWithRetry(
                clock = client.clock,
                retry = opts.retry,
                retryDelay = opts.retryDelay,
                canStart = { client.canStart(opts.networkMode) },
                canContinue = { client.canContinue(opts.networkMode) },
                awaitContinue = { client.awaitContinue(opts.networkMode) },
                onPause = { updateFetch(gen, QueryAction.Pause) { it.copy(fetchStatus = FetchStatus.Paused) } },
                onContinue = { updateFetch(gen, QueryAction.Continue) { it.copy(fetchStatus = FetchStatus.Fetching) } },
                onFail = { count, error ->
                    updateFetch(gen, QueryAction.Failed) { it.copy(failureCount = count, failureReason = error) }
                },
                mayRetry = { !run.retryStopped },
            ) {
                opts.runQueryFn(QueryFunctionContext(client, queryKey, opts.meta, direction, mutableState.value.data, run.scratch), this@Query)
            }
            // W2-13: equal data keeps the old instance. A throwing custom sharing function fails the fetch.
            val shared = opts.share(mutableState.value.data, data)
            val now = client.clock.now()
            val won = finish(gen, QueryAction.Success, { runCacheCallbacks(shared, null) }) {
                it.copy(
                    data = shared,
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
            if (won) deferred.complete(shared)
        } catch (e: CancellationException) {
            // Cancelled by cancel()/restart (already handled) or by the client scope ending.
            if (finish(gen, QueryAction.SetState) { revertedState(it) }) deferred.completeExceptionally(e)
            throw e
        } catch (e: Throwable) {
            val now = client.clock.now()
            val won = finish(gen, QueryAction.Error, { runCacheCallbacks(null, e) }) {
                it.copy(
                    error = e,
                    errorUpdatedAt = now,
                    errorUpdateCount = it.errorUpdateCount + 1,
                    status = QueryStatus.Error,
                    fetchStatus = FetchStatus.Idle,
                    // D28: a failed (background) fetch makes existing data stale.
                    isInvalidated = true,
                )
            }
            if (won) deferred.completeExceptionally(e)
        } finally {
            scheduleGc()
        }
    }

    /**
     * Ends fetch [gen] if it is still the current one: writes the state, runs [beforeNotify] (the cache callbacks,
     * W3-03), then notifies observers and cache listeners.
     */
    private fun finish(
        gen: Long,
        action: QueryAction,
        beforeNotify: (() -> Unit)? = null,
        reducer: (QueryState<T>) -> QueryState<T>,
    ): Boolean {
        val won = synchronized(lock) {
            if (gen != generation) return@synchronized false
            current = null
            mutableState.value = reducer(mutableState.value)
            true
        }
        if (!won) return false
        beforeNotify?.invoke()
        notifyObservers(action)
        return true
    }

    /** W3-03: the query cache's `onSuccess`/`onError` then `onSettled`; a throwing callback goes to the error handler. */
    private fun runCacheCallbacks(data: T?, error: Throwable?) {
        val cache = client.queryCache
        try {
            if (error == null) {
                if (data != null) cache.onSuccess?.invoke(data, this)
            } else {
                cache.onError?.invoke(error, this)
            }
            cache.onSettled?.invoke(data ?: if (error != null) mutableState.value.data else null, error, this)
        } catch (e: Exception) {
            client.errorHandler(e)
        }
    }

    /** SPEC B16: data kept and success, or pending without data; idle; no error. */
    private fun revertedState(s: QueryState<T>): QueryState<T> = s.copy(
        fetchStatus = FetchStatus.Idle,
        status = if (s.data != null) QueryStatus.Success else QueryStatus.Pending,
        error = null,
        failureCount = 0,
        failureReason = null,
    )

    /**
     * Cancels the running fetch, if any (B16). Callers waiting on it get the kept data when [resolveWithData] and the
     * query has data (D25), otherwise a [CancellationException].
     */
    internal fun cancel(revert: Boolean = true, resolveWithData: Boolean = revert) {
        var run: FetchRun<T>? = null
        var kept: T? = null
        synchronized(lock) {
            run = current ?: return@synchronized
            generation++
            current = null
            // W3-09: without revert the state stays as it is at cancel time, only the fetch stops.
            val s = mutableState.value
            mutableState.value = if (revert) revertedState(s) else s.copy(fetchStatus = FetchStatus.Idle)
            kept = mutableState.value.data
        }
        if (run != null) notifyObservers(QueryAction.SetState)
        run?.let {
            it.job.cancel()
            val data = kept
            if (resolveWithData && data != null) {
                it.deferred.complete(data)
            } else {
                it.deferred.completeExceptionally(CancellationException("Query $queryKey was cancelled"))
            }
        }
        if (run != null) scheduleGc()
    }

    // ---- writes from the client ----

    internal fun setData(data: T, updatedAt: Long) = write(QueryAction.Success) {
        val s = mutableState.value
        mutableState.value = s.copy(
            data = options.share(s.data, data),
            dataUpdatedAt = updatedAt,
            dataUpdateCount = s.dataUpdateCount + 1,
            error = null,
            status = QueryStatus.Success,
            isInvalidated = false,
        )
    }

    /**
     * W5-02: replaces the state with a hydrated one when it holds newer data (`dataUpdatedAt`). The fetch status stays
     * as it is, so a running fetch keeps running and still writes its result.
     */
    internal fun hydrate(hydrated: QueryState<T>) {
        val changed = synchronized(lock) {
            val s = mutableState.value
            if (hydrated.dataUpdatedAt <= s.dataUpdatedAt) return@synchronized false
            mutableState.value = hydrated.copy(fetchStatus = s.fetchStatus)
            true
        }
        if (changed) notifyObservers(QueryAction.SetState)
    }

    internal fun invalidate() {
        val changed = synchronized(lock) {
            val s = mutableState.value
            if (!s.isInvalidated) mutableState.value = s.copy(isInvalidated = true)
            !s.isInvalidated
        }
        if (changed) notifyObservers(QueryAction.Invalidate)
    }

    internal fun reset() {
        cancel(resolveWithData = false)
        write(QueryAction.SetState) { mutableState.value = initialStateOf(options) }
    }

    /** Called by the cache on removal: cancels and moves observers to a fresh entry (B29). */
    internal fun destroy() {
        cancel(resolveWithData = false)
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

/** What kind of query an entry is (W5-02): a plain query or an infinite (paged) query. */
public enum class QueryType {
    /** A plain query. */
    Query,

    /** An infinite query: its data is [InfiniteData] and a refetch reloads every page. */
    Infinite,
}
