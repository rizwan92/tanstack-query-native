package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.selects.select
import kotlin.coroutines.cancellation.CancellationException

/**
 * Watches one query for non-Flow code (a ViewModel, a test, an adapter). The query counts as active only
 * between [subscribe] and [unsubscribe]. [select] transforms the data for this observer only (B21); it re-runs only
 * when the data or the select function changes, and a throwing select makes the result an error (W2-04).
 * Prefer [QueryClient.watch] in coroutine code.
 */
public class QueryObserver<T : Any, R>(
    private val client: QueryClient,
    options: QueryOptions<T>,
    select: (T) -> R,
) {
    private val lock = Any()
    private var currentOptions: QueryOptions<T> = options
    private var select: (T) -> R = select

    @Volatile
    private var resolved: ResolvedQueryOptions<T> = client.resolve(options)

    // Like TanStack, an observer's options reach its query at once (e.g. initialData, D11), subscribed or not.
    @Volatile
    private var query: Query<T> = client.buildQuery(resolved).also { it.updateOptions(resolved) }
    private var subscribed = false
    private var lastDefinedData: T? = null
    private var lastQueryWithData: Query<T>? = null
    private var intervalJob: Job? = null
    private var intervalKey: Pair<Long, Boolean>? = null
    private var staleJob: Job? = null
    private var optionsChanged = false

    /** W5-05: subscribed while the client restored its cache; the mount rule runs when restoring ends. */
    private var mountAfterRestore = false

    /** Data and error update counts of [query] when this observer attached to it (W2-11 `isFetchedAfterMount`). */
    private var mountCounts: Pair<Int, Int> = countsOf(query)

    // W2-04: the last select input, function and outcome; select runs again only when one of the inputs changes.
    private var selectInput: T? = null
    private var selectFnUsed: ((T) -> R)? = null
    private var selectOutcome: Result<R>? = null
    private var lastSelected: R? = null

    // Placeholder memo: computed again only when its function or inputs change.
    private var placeholderFnUsed: ((T?, Query<T>?) -> T?)? = null
    private var placeholderInputs: Pair<T?, Query<T>?>? = null
    private var placeholderValue: T? = null

    /** Called after every delivery of [result]; used by the infinite observer. */
    internal var onPublish: (() -> Unit)? = null

    /** The latest result, delivered or not (W3-13 `getCurrentResult`). */
    @Volatile
    private var current: QueryResult<R> = synchronized(lock) { computeResult() }

    /** The result the next delivery publishes (W3-12, W3-14). */
    private var toPublish: QueryResult<R> = current

    private val mutableResult = MutableStateFlow(current)

    /**
     * The delivered result: it changes only when the result changes (B04) and, with `notifyOnChangeProps`, only when
     * a watched property changed (W3-14). Deliveries go through the client's [NotifyManager] (W3-12).
     */
    public val result: StateFlow<QueryResult<R>> = mutableResult.asStateFlow()

    /** The options given last. */
    public val options: QueryOptions<T> get() = synchronized(lock) { currentOptions }

    init {
        client.queryCache.notify(QueryCacheEvent.ObserverResultsUpdated(query, this))
    }

    /** The latest result, also when [result] did not deliver it (notify batching or `notifyOnChangeProps`). */
    public fun getCurrentResult(): QueryResult<R> = current

    internal val isEnabled: Boolean get() = resolved.isEnabled(query)
    internal val currentQuery: Query<T> get() = synchronized(lock) { query }
    internal val hasTimers: Boolean get() = synchronized(lock) { intervalJob != null || staleJob != null }

    internal fun staleTimeFor(q: Query<T>): StaleTime = resolved.staleTimeFor(q)

    private fun countsOf(q: Query<T>): Pair<Int, Int> = q.state.value.let { it.dataUpdateCount to it.errorUpdateCount }

    /** Attaches to [q]; must hold [lock]. */
    private fun attachLocked(q: Query<T>) {
        if (q !== query) {
            query = q
            mountCounts = countsOf(q)
        }
    }

    /** Starts observing: the query becomes active and the mount rule applies (B09). */
    public fun subscribe() {
        // The query may have been removed while unsubscribed: attach to the cached one for this key.
        val cached = client.buildQuery(resolved)
        val (q, opts) = synchronized(lock) {
            if (subscribed) return
            subscribed = true
            if (cached.queryHash == resolved.queryHash) attachLocked(cached)
            query to resolved
        }
        q.addObserver(this, opts)
        mountFetch(q, opts)
        updateInterval()
        recompute()
    }

    /** Stops observing; with no observers left the query is collected after `gcTime` (B14). */
    public fun unsubscribe() {
        val q = synchronized(lock) {
            if (!subscribed) return
            subscribed = false
            intervalJob?.cancel()
            staleJob?.cancel()
            intervalJob = null
            intervalKey = null
            staleJob = null
            query
        }
        q.removeObserver(this)
    }

    /** Changes options; a new key moves this observer to that query (B22). */
    public fun setOptions(options: QueryOptions<T>, select: (T) -> R = this.select) {
        val newResolved = client.resolve(options)
        val newQuery = client.buildQuery(newResolved)
        val (prevQuery, prevResolved, isSubscribed) = synchronized(lock) {
            val previous = Triple(query, resolved, subscribed)
            if (options != currentOptions) optionsChanged = true
            currentOptions = options
            this.select = select
            resolved = newResolved
            attachLocked(newQuery)
            previous
        }
        newQuery.updateOptions(newResolved)
        val changed = synchronized(lock) { optionsChanged.also { optionsChanged = false } }
        if (changed) client.queryCache.notify(QueryCacheEvent.ObserverOptionsUpdated(newQuery, this))
        if (isSubscribed) {
            if (newQuery !== prevQuery) {
                prevQuery.removeObserver(this)
                newQuery.addObserver(this, newResolved)
                mountFetch(newQuery, newResolved)
            } else {
                val becameEnabled = !prevResolved.isEnabled(newQuery) && newResolved.isEnabled(newQuery)
                val stale = isStaleByTime(newQuery.state.value, newResolved.staleTimeFor(newQuery), client.clock.now())
                if (becameEnabled && stale) newQuery.fetch(newResolved)
            }
            updateInterval()
        }
        recompute()
    }

    /** Refetches now, cancelling a running fetch (B17); works when disabled (B11). */
    public fun refetch() {
        val (q, opts) = synchronized(lock) { query to resolved }
        q.fetch(opts, cancelRefetch = true)
    }

    /**
     * Refetches and waits; returns the result after the fetch. Errors are in the result; with [throwOnError] the
     * fetch error is thrown instead (W2-05).
     */
    public suspend fun refetchAsync(throwOnError: Boolean = false): QueryResult<R> {
        val (q, opts) = synchronized(lock) { query to resolved }
        val deferred = q.fetch(opts, cancelRefetch = true)
        if (throwOnError) {
            try {
                deferred.await()
            } catch (_: CancellationException) {
                currentCoroutineContext().ensureActive() // a cancelled fetch is not an error (B16)
            }
        } else {
            deferred.join()
        }
        recompute() // also when not subscribed, the returned result is up to date
        return current
    }

    /**
     * The result for [options] without subscribing (W3-13, TanStack `getOptimisticResult`), as the first frame of a
     * screen would show it: when subscribing would fetch, it already shows the fetch (`isLoading` with no data). For
     * this observer's own query it also becomes [getCurrentResult].
     */
    public fun getOptimisticResult(options: QueryOptions<T>): QueryResult<R> {
        val opts = client.resolve(options)
        val q = client.buildQuery(opts)
        return synchronized(lock) {
            // W5-05: while the cache is restored nothing fetches, so the first frame shows `idle`.
            val optimistic = !subscribed && !client.isRestoring.value && shouldFetchOnMount(q, opts)
            val r = computeResultFor(q, opts, optimistic)
            if (q === query) current = r
            r
        }
    }

    /**
     * Fetches the query for [options] and returns its result (W3-13, TanStack `fetchOptimistic`). It returns as soon
     * as the fetch ends, or earlier when the query gets data while the fetch continues (for example from
     * `setQueryData`). A failed fetch throws.
     */
    public suspend fun fetchOptimistic(options: QueryOptions<T>): QueryResult<R> {
        val opts = client.resolve(options)
        val q = client.buildQuery(opts)
        val early = CompletableDeferred<Unit>()
        val handle = client.queryCache.subscribe { event ->
            if (event is QueryCacheEvent.Updated && event.query.queryHash == q.queryHash && q.state.value.data != null) {
                early.complete(Unit)
            }
        }
        try {
            val fetch = q.fetch(opts)
            select {
                fetch.onJoin {}
                early.onJoin {}
            }
            if (!early.isCompleted) fetch.await()
        } finally {
            handle.dispose()
        }
        return synchronized(lock) { computeResultFor(q, opts, optimistic = false) }
    }

    /**
     * True when the current result is an error and the `throwOnError` option says to throw it (W2-05). Adapters use
     * it to rethrow the error to their error boundary.
     */
    public fun shouldThrowError(): Boolean {
        val r = current
        val error = r.error ?: return false
        val (q, opts) = synchronized(lock) { query to resolved }
        return r.isError && opts.shouldThrow(error, q)
    }

    internal fun fetch(direction: FetchDirection?, cancelRefetch: Boolean) =
        synchronized(lock) { query to resolved }.let { (q, opts) -> q.fetch(opts, cancelRefetch, direction) }

    // ---- triggers ----

    /** The mount rule (B09), held back while the client restores its cache (W5-05). */
    private fun mountFetch(q: Query<T>, opts: ResolvedQueryOptions<T>) {
        if (client.isRestoring.value) {
            synchronized(lock) { mountAfterRestore = true }
            return
        }
        if (shouldFetchOnMount(q, opts)) q.fetch(opts)
    }

    /** W5-05: restoring ended; an observer that subscribed meanwhile applies the mount rule to the restored data. */
    internal fun onRestored() {
        val (q, opts) = synchronized(lock) {
            if (!subscribed || !mountAfterRestore) return
            mountAfterRestore = false
            query to resolved
        }
        mountFetch(q, opts)
    }

    /** TanStack `shouldFetchOnMount`: load when empty (unless an error and `retryOnMount = false`), else the mount rule. */
    private fun shouldFetchOnMount(q: Query<T>, opts: ResolvedQueryOptions<T>): Boolean {
        if (!opts.isEnabled(q)) return false
        val s = q.state.value
        if (s.data == null) return !(s.status == QueryStatus.Error && !opts.retryOnMount) // W2-10
        return shouldFetchOn(q, opts, opts.refetchOnMount)
    }

    /** Mount, focus and reconnect rule; a [StaleTime.Static] query never refetches by a trigger (W2-01). */
    private fun shouldFetchOn(q: Query<T>, opts: ResolvedQueryOptions<T>, mode: RefetchMode): Boolean {
        if (!opts.isEnabled(q)) return false
        val staleTime = opts.staleTimeFor(q)
        if (staleTime is StaleTime.Static) return false
        return when (mode.resolve(q)) {
            RefetchMode.Always -> true
            RefetchMode.Never -> false
            RefetchMode.IfStale -> isStaleByTime(q.state.value, staleTime, client.clock.now())
            is RefetchMode.Computed -> false // resolve() never returns this
        }
    }

    internal fun onFocus() = onTrigger { it.refetchOnFocus }

    internal fun onReconnect() = onTrigger { it.refetchOnReconnect }

    private fun onTrigger(mode: (ResolvedQueryOptions<T>) -> RefetchMode) {
        val (q, opts) = synchronized(lock) { query to resolved }
        if (shouldFetchOn(q, opts, mode(opts))) q.fetch(opts)
    }

    /**
     * Starts, keeps or stops polling (B12, D06, D27). The interval function is evaluated on every update (W2-02); the
     * loop restarts only when the interval or the background flag changes.
     */
    private fun updateInterval() {
        synchronized(lock) {
            val q = query
            val interval = if (subscribed && resolved.isEnabled(q)) resolved.refetchIntervalFor(q) else null
            val ms = interval?.takeIf { it.isPositive() && !it.isInfinite() }?.inWholeMilliseconds
            val background = resolved.refetchIntervalInBackground
            val key = ms?.let { it to background }
            if (key == intervalKey) return
            intervalJob?.cancel()
            intervalJob = null
            intervalKey = key
            if (ms == null) return
            intervalJob = client.scope.launch {
                while (isActive) {
                    client.clock.sleep(ms)
                    // W2-16: polling continues while unfocused only with refetchIntervalInBackground.
                    if (background || client.focusManager.isFocused) fetch(null, cancelRefetch = false)
                }
            }
        }
    }

    // ---- results ----

    internal fun onQueryUpdate() = recompute()

    internal fun refresh() = recompute()

    internal fun onQueryRemoved(removed: Query<T>) {
        val (fresh, opts, isSubscribed) = synchronized(lock) {
            if (query !== removed) return
            attachLocked(client.buildQuery(resolved))
            Triple(query, resolved, subscribed)
        }
        if (isSubscribed) {
            fresh.addObserver(this, opts)
            mountFetch(fresh, opts) // D03: apply the mount rule
        }
        recompute()
    }

    private fun recompute() {
        var changed = false
        var notify = false
        val (isSubscribed, q) = synchronized(lock) {
            val prev = current
            val next = computeResult()
            current = next
            changed = next != prev
            if (changed && shouldNotify(prev, next)) {
                toPublish = next
                notify = true
            }
            scheduleStaleTimer()
            subscribed to query
        }
        if (isSubscribed) updateInterval()
        if (changed) client.queryCache.notify(QueryCacheEvent.ObserverResultsUpdated(q, this))
        if (notify) client.notifyManager.schedule(::publish)
    }

    /** Delivers the latest notified result. */
    private fun publish() {
        mutableResult.value = synchronized(lock) { toPublish }
        onPublish?.invoke()
    }

    /** W3-14: notify when a watched property changed; with `throwOnError`, also when the error changed. */
    private fun shouldNotify(prev: QueryResult<R>, next: QueryResult<R>): Boolean {
        val props = resolved.notifyOnChangeProps.resolve() as? NotifyOnChangeProps.Props ?: return true
        if (resolved.throwOnErrorSet && prev.error != next.error) return true
        return props.props.any { it.read(prev) != it.read(next) }
    }

    /** Re-emits when the data turns stale by time, so `isStale` stays true to the clock. */
    private fun scheduleStaleTimer() {
        staleJob?.cancel()
        staleJob = null
        val q = query
        val s = q.state.value
        // D27: a disabled observer is never stale, so it needs no stale timer.
        if (!subscribed || !resolved.isEnabled(q) || s.data == null || s.isInvalidated) return
        val staleTime = resolved.staleTimeFor(q) as? StaleTime.Fixed ?: return
        if (staleTime.duration.isInfinite()) return
        val wait = s.dataUpdatedAt + staleTime.duration.inWholeMilliseconds - client.clock.now()
        if (wait <= 0) return
        staleJob = client.scope.launch {
            client.clock.sleep(wait)
            recompute()
        }
    }

    /** W2-12: the placeholder, computed again only when its function, the previous data or the previous query changed. */
    private fun placeholderFor(fn: (T?, Query<T>?) -> T?): T? {
        val inputs = lastDefinedData to lastQueryWithData
        val memo = placeholderInputs
        if (placeholderFnUsed === fn && memo != null && memo.first === inputs.first && memo.second === inputs.second) {
            return placeholderValue
        }
        val value = fn(inputs.first, inputs.second)
        placeholderFnUsed = fn
        placeholderInputs = inputs
        placeholderValue = value
        return value
    }

    /** W2-04: runs [select] on [raw] unless the same input and function already ran. */
    private fun selectOutcomeFor(raw: T): Result<R> {
        val fn = select
        val memo = selectOutcome
        if (memo != null && selectInput === raw && selectFnUsed === fn) return memo
        val outcome = try {
            val value = fn(raw)
            Result.success(if (resolved.sharesStructure) replaceEqualDeep(lastSelected, value) else value)
        } catch (e: Exception) {
            Result.failure(e)
        }
        outcome.onSuccess { lastSelected = it }
        selectInput = raw
        selectFnUsed = fn
        selectOutcome = outcome
        return outcome
    }

    private fun computeResult(): QueryResult<R> = computeResultFor(query, resolved, optimistic = false)

    /** The result of [q] for [opts]; [optimistic] shows the fetch that subscribing would start (W3-13). */
    private fun computeResultFor(q: Query<T>, opts: ResolvedQueryOptions<T>, optimistic: Boolean): QueryResult<R> {
        var s = q.state.value
        if (optimistic) {
            s = s.copy(
                fetchStatus = if (client.canStart(opts.networkMode)) FetchStatus.Fetching else FetchStatus.Paused,
                status = if (s.data == null) QueryStatus.Pending else s.status,
                error = if (s.data == null) null else s.error,
            )
        }
        var raw: T? = s.data
        var status = s.status
        var isPlaceholder = false
        if (raw != null) {
            lastDefinedData = raw
            lastQueryWithData = q
        } else if (s.status == QueryStatus.Pending) {
            val placeholder = opts.placeholderData?.let(::placeholderFor)
            if (placeholder != null) {
                raw = placeholder
                status = QueryStatus.Success
                isPlaceholder = true
            }
        }
        var data: R? = null
        var error = s.error
        if (raw != null) {
            val outcome = selectOutcomeFor(raw)
            val selectError = outcome.exceptionOrNull()
            if (selectError == null) {
                data = outcome.getOrNull()
            } else {
                // W2-04: a throwing select is an error result that keeps the last good selected data.
                data = lastSelected
                error = selectError
                status = QueryStatus.Error
                isPlaceholder = false
            }
        }
        val enabled = opts.isEnabled(q)
        val (mountData, mountErrors) = mountCounts
        return QueryResult(
            data = data,
            error = error,
            status = status,
            fetchStatus = s.fetchStatus,
            dataUpdatedAt = s.dataUpdatedAt,
            errorUpdatedAt = s.errorUpdatedAt,
            failureCount = s.failureCount,
            failureReason = s.failureReason,
            isPlaceholderData = isPlaceholder,
            isStale = enabled && isStaleByTime(s, opts.staleTimeFor(q), client.clock.now()), // D27
            isFetched = s.dataUpdateCount > 0 || s.errorUpdateCount > 0,
            isFetchedAfterMount = s.dataUpdateCount > mountData || s.errorUpdateCount > mountErrors,
            isEnabled = enabled,
        ).also { it.owner = this }
    }
}

/** An observer without `select`. */
public fun <T : Any> QueryObserver(client: QueryClient, options: QueryOptions<T>): QueryObserver<T, T> =
    QueryObserver(client, options) { it }
