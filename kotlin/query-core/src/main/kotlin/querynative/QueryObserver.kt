package querynative

import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.time.Duration

/**
 * Watches one query for non-Flow code (a ViewModel, a test, an adapter). The query counts as active only
 * between [subscribe] and [unsubscribe]. [select] transforms the data for this observer only (B21).
 * Prefer [QueryClient.watch] in coroutine code.
 */
public class QueryObserver<T : Any, R>(
    private val client: QueryClient,
    options: QueryOptions<T>,
    select: (T) -> R,
) {
    private val lock = Any()
    private var options: QueryOptions<T> = options
    private var select: (T) -> R = select
    private var resolved: ResolvedQueryOptions<T> = client.resolve(options)
    // Like TanStack, an observer's options reach its query at once (e.g. initialData, D11), subscribed or not.
    private var query: Query<T> = client.buildQuery(resolved).also { it.updateOptions(resolved) }
    private var subscribed = false
    private var lastDefinedData: T? = null
    private var intervalJob: Job? = null
    private var staleJob: Job? = null

    /** Called after every result change; used by the infinite observer. */
    internal var onResultChange: (() -> Unit)? = null

    private val mutableResult = MutableStateFlow(synchronized(lock) { computeResult() })

    /** The latest result; emits only when it changes (B04). */
    public val result: StateFlow<QueryResult<R>> = mutableResult.asStateFlow()

    internal val isEnabled: Boolean get() = resolved.enabled
    internal val staleTime: Duration get() = resolved.staleTime
    internal val currentQuery: Query<T> get() = synchronized(lock) { query }
    internal val currentOptions: ResolvedQueryOptions<T> get() = synchronized(lock) { resolved }
    internal val hasTimers: Boolean get() = synchronized(lock) { intervalJob != null || staleJob != null }

    /** Starts observing: the query becomes active and the mount rule applies (B09). */
    public fun subscribe() {
        // The query may have been removed while unsubscribed: attach to the cached one for this key.
        val cached = client.buildQuery(synchronized(lock) { resolved })
        val (q, opts) = synchronized(lock) {
            if (subscribed) return
            subscribed = true
            if (cached.queryKey == resolved.queryKey) query = cached
            query to resolved
        }
        q.addObserver(this, opts)
        if (shouldFetchOnMount(q, opts)) q.fetch(opts)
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
            this.options = options
            this.select = select
            resolved = newResolved
            query = newQuery
            previous
        }
        newQuery.updateOptions(newResolved)
        if (isSubscribed) {
            if (newQuery !== prevQuery) {
                prevQuery.removeObserver(this)
                newQuery.addObserver(this, newResolved)
                if (shouldFetchOnMount(newQuery, newResolved)) newQuery.fetch(newResolved)
            } else {
                val becameEnabled = !prevResolved.enabled && newResolved.enabled
                if (becameEnabled && isStaleByTime(newQuery.state.value, newResolved.staleTime, client.clock.now())) {
                    newQuery.fetch(newResolved)
                }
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

    /** Refetches and waits; returns the result after the fetch. Errors are in the result. */
    public suspend fun refetchAsync(): QueryResult<R> {
        val (q, opts) = synchronized(lock) { query to resolved }
        q.fetch(opts, cancelRefetch = true).join()
        recompute() // also when not subscribed, the returned result is up to date
        return result.value
    }

    internal fun fetch(direction: FetchDirection?, cancelRefetch: Boolean) =
        synchronized(lock) { query to resolved }.let { (q, opts) -> q.fetch(opts, cancelRefetch, direction) }

    // ---- triggers ----

    private fun shouldFetchOnMount(q: Query<T>, opts: ResolvedQueryOptions<T>): Boolean {
        if (!opts.enabled) return false
        if (q.state.value.data == null) return true
        return shouldFetchOn(q, opts, opts.refetchOnMount)
    }

    private fun shouldFetchOn(q: Query<T>, opts: ResolvedQueryOptions<T>, mode: RefetchMode): Boolean =
        opts.enabled && when (mode) {
            RefetchMode.Always -> true
            RefetchMode.Never -> false
            RefetchMode.IfStale -> isStaleByTime(q.state.value, opts.staleTime, client.clock.now())
        }

    internal fun onFocus() = onTrigger { it.refetchOnFocus }

    internal fun onReconnect() = onTrigger { it.refetchOnReconnect }

    private fun onTrigger(mode: (ResolvedQueryOptions<T>) -> RefetchMode) {
        val (q, opts) = synchronized(lock) { query to resolved }
        if (shouldFetchOn(q, opts, mode(opts))) q.fetch(opts)
    }

    private fun updateInterval() {
        synchronized(lock) {
            intervalJob?.cancel()
            intervalJob = null
            val interval = resolved.refetchInterval ?: return
            if (!subscribed || !resolved.enabled || !interval.isPositive() || interval.isInfinite()) return
            intervalJob = client.scope.launch {
                while (isActive) {
                    client.clock.sleep(interval.inWholeMilliseconds)
                    if (client.focusManager.isFocused) fetch(null, cancelRefetch = false)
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
            query = client.buildQuery(resolved)
            Triple(query, resolved, subscribed)
        }
        if (isSubscribed) {
            fresh.addObserver(this, opts)
            if (shouldFetchOnMount(fresh, opts)) fresh.fetch(opts) // D03: apply the mount rule
        }
        recompute()
    }

    private fun recompute() {
        synchronized(lock) {
            mutableResult.value = computeResult()
            scheduleStaleTimer()
        }
        onResultChange?.invoke()
    }

    /** Re-emits when the data turns stale by time, so `isStale` stays true to the clock. */
    private fun scheduleStaleTimer() {
        staleJob?.cancel()
        staleJob = null
        val s = query.state.value
        val staleTime = resolved.staleTime
        // D27: a disabled observer is never stale, so it needs no stale timer.
        if (!subscribed || !resolved.enabled || s.data == null || s.isInvalidated || staleTime.isInfinite()) return
        val wait = s.dataUpdatedAt + staleTime.inWholeMilliseconds - client.clock.now()
        if (wait <= 0) return
        staleJob = client.scope.launch {
            client.clock.sleep(wait)
            recompute()
        }
    }

    private fun computeResult(): QueryResult<R> {
        val s = query.state.value
        var raw: T? = s.data
        var status = s.status
        var isPlaceholder = false
        if (raw != null) {
            lastDefinedData = raw
        } else if (s.status == QueryStatus.Pending) {
            val placeholder = resolved.placeholderData?.invoke(lastDefinedData)
            if (placeholder != null) {
                raw = placeholder
                status = QueryStatus.Success
                isPlaceholder = true
            }
        }
        return QueryResult(
            data = raw?.let(select),
            error = s.error,
            status = status,
            fetchStatus = s.fetchStatus,
            dataUpdatedAt = s.dataUpdatedAt,
            errorUpdatedAt = s.errorUpdatedAt,
            failureCount = s.failureCount,
            failureReason = s.failureReason,
            isPlaceholderData = isPlaceholder,
            isStale = resolved.enabled && isStaleByTime(s, resolved.staleTime, client.clock.now()), // D27
            isFetched = s.dataUpdateCount > 0 || s.errorUpdateCount > 0,
        ).also { it.owner = this }
    }
}

/** An observer without `select`. */
public fun <T : Any> QueryObserver(client: QueryClient, options: QueryOptions<T>): QueryObserver<T, T> =
    QueryObserver(client, options) { it }
