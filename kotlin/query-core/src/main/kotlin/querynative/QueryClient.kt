package querynative

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.DisposableHandle
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.coroutines.cancellation.CancellationException

/**
 * The server-state cache: holds every query and mutation, runs fetches and timers in [scope], and is safe to
 * call from any thread (SPEC §8–§9). One client per app is the normal use. It follows focus and network from
 * creation (D08); [unmount] stops that.
 */
public class QueryClient(
    /** Client-wide defaults. */
    public val defaultOptions: DefaultOptions = DefaultOptions(),
    /** Source of time. */
    public val clock: QueryClock = SystemQueryClock,
    /** App focus. */
    public val focusManager: FocusManager = FocusManager(),
    /** Network state. */
    public val onlineManager: OnlineManager = OnlineManager(),
    /** Where fetches, mutations and timers run. */
    public val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
    /**
     * Receives errors that have no caller to go to, such as a mutation `onError`/`onSettled` hook that throws while
     * the mutation already failed (D21). Default: ignore.
     */
    public val errorHandler: (Throwable) -> Unit = {},
    /** Every query of this client, with the cache-level callbacks and events (W3-01–W3-03). */
    public val queryCache: QueryCache = QueryCache(),
    /** Every mutation of this client, with the cache-level callbacks and events (W3-04–W3-06). */
    public val mutationCache: MutationCache = MutationCache(),
    /** Delivers observer results and batches notifications (W3-12). Default: the shared [querynative.notifyManager]. */
    public val notifyManager: NotifyManager = querynative.notifyManager,
) {
    private val lock = Any()
    private val queryDefaults = CopyOnWriteArrayList<Pair<QueryKey, QueryDefaults>>()
    private val mutationDefaults = CopyOnWriteArrayList<Pair<QueryKey, MutationOptions<*, *, *>>>()
    private val changes = MutableStateFlow(0L)
    private var managerHandles: List<DisposableHandle> = emptyList()
    private var restoringCount = 0
    private val restoringState = MutableStateFlow(false)

    /**
     * True while a persisted cache is being restored (W5-05), e.g. by [persistQueryClient]. Observers that subscribe
     * meanwhile do not fetch and focus or reconnect do not refetch; when restoring ends, those observers apply the
     * mount rule to the restored data.
     */
    public val isRestoring: StateFlow<Boolean> = restoringState.asStateFlow()

    /** Runs [block] (an app's own cache restore) with [isRestoring] set (W5-05); nested calls are counted. */
    public suspend fun <R> restoring(block: suspend () -> R): R {
        beginRestoring()
        try {
            return block()
        } finally {
            endRestoring()
        }
    }

    internal fun beginRestoring() {
        synchronized(lock) {
            restoringCount++
            restoringState.value = true
        }
    }

    internal fun endRestoring() {
        val ended = synchronized(lock) {
            restoringCount = (restoringCount - 1).coerceAtLeast(0)
            (restoringCount == 0).also { if (it) restoringState.value = false }
        }
        if (ended) notifyManager.batch { onTrigger { it.onRestored() } }
    }

    init {
        queryCache.attach(this)
        mutationCache.attach(this)
        mount()
    }

    // ---- internals shared with Query, observers and mutations ----

    internal fun notifyChange() = changes.update { it + 1 }

    /** A first attempt may run now (W2-07: `offlineFirst` and `always` ignore the network). */
    internal fun canStart(mode: NetworkMode): Boolean = mode != NetworkMode.Online || onlineManager.isOnline

    /** A retry may run now: focused (W2-08) and, unless `always`, online. */
    internal fun canContinue(mode: NetworkMode): Boolean =
        focusManager.isFocused && (mode == NetworkMode.Always || onlineManager.isOnline)

    /** Suspends until [canContinue] holds. */
    internal suspend fun awaitContinue(mode: NetworkMode) {
        combine(focusManager.flow, onlineManager.flow) { focused, online -> focused && (mode == NetworkMode.Always || online) }
            .first { it }
    }

    /** Defaults of every `setQueryDefaults` registration whose key partially matches [queryKey] (D18), in order. */
    public fun getQueryDefaults(queryKey: QueryKey): QueryDefaults {
        var merged = QueryDefaults()
        for ((prefix, defaults) in queryDefaults) {
            if (queryKey.matches(prefix)) merged = merged.mergedWith(defaults)
        }
        return merged
    }

    /** [options] with every unset field from the client defaults, then the key defaults (W3-08). */
    public fun <T : Any> defaultQueryOptions(options: QueryOptions<T>): QueryOptions<T> =
        defaultOptions.queries.mergedWith(getQueryDefaults(options.queryKey)).applyTo(options)

    internal fun <T : Any> resolve(options: QueryOptions<T>, imperative: Boolean = false): ResolvedQueryOptions<T> {
        val merged = defaultOptions.queries.mergedWith(getQueryDefaults(options.queryKey))
        return ResolvedQueryOptions.from(options, merged, imperative)
    }

    internal fun <T : Any> buildQuery(options: ResolvedQueryOptions<T>): Query<T> = queryCache.buildResolved(options)

    /** The cached query for [key], hashed with the matching defaults' `queryKeyHashFn` (W2-14). */
    private fun queryFor(key: QueryKey): Query<*>? = queryCache.get(resolve(QueryOptions<Any>(key)).queryHash)

    /** Client defaults < matching mutation defaults (registration order) < [options] (B45). */
    @Suppress("UNCHECKED_CAST")
    internal fun <TData, TVariables, TContext> mergeMutationOptions(
        options: MutationOptions<TData, TVariables, TContext>,
    ): MutationOptions<TData, TVariables, TContext> {
        var merged = MutationOptions<TData, TVariables, TContext>(
            retry = defaultOptions.mutations.retry,
            retryDelay = defaultOptions.mutations.retryDelay,
            networkMode = defaultOptions.mutations.networkMode,
            gcTime = defaultOptions.mutations.gcTime,
        )
        val key = options.mutationKey
        if (key != null) {
            for ((prefix, defaults) in mutationDefaults) {
                if (key.matches(prefix)) merged = merged.mergedWith(defaults as MutationOptions<TData, TVariables, TContext>)
            }
        }
        return merged.mergedWith(options)
    }

    /** Defaults of every `setMutationDefaults` registration whose key partially matches [mutationKey] (W3-08). */
    @Suppress("UNCHECKED_CAST")
    public fun getMutationDefaults(mutationKey: QueryKey): MutationOptions<Any?, Any?, Any?> {
        var merged = MutationOptions<Any?, Any?, Any?>()
        for ((prefix, defaults) in mutationDefaults) {
            if (mutationKey.matches(prefix)) merged = merged.mergedWith(defaults as MutationOptions<Any?, Any?, Any?>)
        }
        return merged
    }

    // ---- observing ----

    /**
     * Observes a query: subscribes when collected (the query becomes active), unsubscribes when the collector is
     * cancelled. Emits only when the result changes.
     */
    public fun <T : Any> watch(options: QueryOptions<T>): Flow<QueryResult<T>> = watch(options) { it }

    /** Observes a query with an observer-level [select] transform (B21). */
    public fun <T : Any, R> watch(options: QueryOptions<T>, select: (T) -> R): Flow<QueryResult<R>> = flow {
        val observer = QueryObserver(this@QueryClient, options, select)
        observer.subscribe()
        try {
            emitAll(observer.result)
        } finally {
            observer.unsubscribe()
        }
    }

    /** Observes an infinite query; see [watch]. */
    public fun <TPage : Any, TParam> watchInfinite(
        options: InfiniteQueryOptions<TPage, TParam>,
    ): Flow<InfiniteQueryResult<TPage, TParam>> = flow {
        val observer = InfiniteQueryObserver(this@QueryClient, options)
        observer.subscribe()
        try {
            emitAll(observer.result)
        } finally {
            observer.unsubscribe()
        }
    }

    /** A new observer for mutations with these options. */
    public fun <TData, TVariables, TContext> mutation(
        options: MutationOptions<TData, TVariables, TContext>,
    ): MutationObserver<TData, TVariables, TContext> = MutationObserver(this, options)

    // ---- reading and writing the cache ----

    /** Cached data for [queryKey] without a type check, or null; never fetches. */
    public fun queryData(queryKey: QueryKey): Any? = queryFor(queryKey)?.state?.value?.data

    /** Cached state for [queryKey] without a type check, or null. */
    public fun queryState(queryKey: QueryKey): QueryState<*>? = queryFor(queryKey)?.state?.value

    /**
     * Writes [data] now without a type check (B25): creates the query if missing. Prefer [setQueryData]; one key
     * with two data types is a programmer error (D15).
     */
    @Suppress("UNCHECKED_CAST")
    public fun writeQueryData(queryKey: QueryKey, data: Any, updatedAt: Long? = null) {
        val query = (queryFor(queryKey) ?: buildQuery(resolve(QueryOptions<Any>(queryKey)))) as Query<Any>
        query.setData(data, updatedAt ?: clock.now())
    }

    /** Cached data for [queryKey], or null when missing or of another type (B24, D15); never fetches. */
    public inline fun <reified T : Any> getQueryData(queryKey: QueryKey): T? = queryData(queryKey) as? T

    /** Cached state for [queryKey], or null when missing or when its data is of another type (D15). */
    @Suppress("UNCHECKED_CAST")
    public inline fun <reified T : Any> getQueryState(queryKey: QueryKey): QueryState<T>? {
        val state = queryState(queryKey) ?: return null
        if (state.data != null && state.data !is T) return null
        return state as QueryState<T>
    }

    /**
     * Writes data now (B25): creates the query if missing; [updater] gets the old data (null when missing or of
     * another type, D15); returning null leaves the query unchanged. Returns the data now in the cache.
     */
    public inline fun <reified T : Any> setQueryData(
        queryKey: QueryKey,
        updatedAt: Long? = null,
        updater: (T?) -> T?,
    ): T? {
        val old = queryData(queryKey) as? T
        val next = updater(old) ?: return old
        writeQueryData(queryKey, next, updatedAt)
        return next
    }

    /** Every query matching [filters]; same as `queryCache.findAll`. */
    public fun findQueries(filters: QueryFilters = QueryFilters()): List<Query<*>> = queryCache.findAll(filters)

    /** `(key, data)` of every query matching [filters] (W3-07); data is null for a query without data. */
    public fun getQueriesData(filters: QueryFilters): List<Pair<QueryKey, Any?>> =
        findQueries(filters).map { it.queryKey to it.state.value.data }

    /**
     * Updates every query matching [filters] with [updater] (W3-07), like [setQueryData] per query, in one notify
     * batch. Creates no query. Returns `(key, data now in the cache)` per matching query.
     */
    public inline fun <reified T : Any> setQueriesData(
        filters: QueryFilters,
        updatedAt: Long? = null,
        crossinline updater: (T?) -> T?,
    ): List<Pair<QueryKey, T?>> = notifyManager.batch {
        findQueries(filters).map { query -> query.queryKey to setQueryData<T>(query.queryKey, updatedAt) { updater(it) } }
    }

    /**
     * Returns cached data if fresh, else fetches (deduplicated) and returns it or throws (B26). No retry by default
     * (D13). `enabled` is ignored; [StaleTime.Static] data is returned even when invalidated (W2-01).
     */
    public suspend fun <T : Any> fetchQuery(options: QueryOptions<T>): T {
        val resolved = resolve(options, imperative = true)
        val query = buildQuery(resolved)
        val s = query.state.value
        val data = s.data
        if (data != null && !isStaleByTime(s, resolved.staleTimeFor(query), clock.now())) return data
        return query.fetch(resolved).await()
    }

    /** [fetchQuery] with [select] applied to the returned data; the cache keeps the raw data (W2-04). */
    public suspend fun <T : Any, R> fetchQuery(options: QueryOptions<T>, select: (T) -> R): R = select(fetchQuery(options))

    /** Like [fetchQuery] but never throws and returns nothing. */
    public suspend fun <T : Any> prefetchQuery(options: QueryOptions<T>) {
        try {
            fetchQuery(options)
        } catch (_: Exception) {
            currentCoroutineContext().ensureActive()
        }
    }

    /**
     * Cached data if any (fresh or not, `initialData` included), else fetches it. With [revalidateIfStale] stale
     * cached data is returned at once and refetched in the background (W3-10).
     */
    public suspend inline fun <reified T : Any> ensureQueryData(options: QueryOptions<T>, revalidateIfStale: Boolean = false): T =
        cachedForEnsure(options, revalidateIfStale) as? T ?: fetchQuery(options)

    /** The cached data of the query for [options] (created if missing); starts a background refetch when asked. */
    @PublishedApi
    internal fun <T : Any> cachedForEnsure(options: QueryOptions<T>, revalidateIfStale: Boolean): Any? {
        val resolved = resolve(options, imperative = true)
        val query = buildQuery(resolved)
        val state = query.state.value
        val data = state.data ?: return null
        if (revalidateIfStale && isStaleByTime(state, resolved.staleTimeFor(query), clock.now())) {
            scope.launch { prefetchQuery(options) }
        }
        return data
    }

    /**
     * Loads an infinite query if not fresh and returns its data (W3-10): the first page, or up to
     * [InfiniteQueryOptions.pages] pages.
     */
    public suspend fun <TPage : Any, TParam> fetchInfiniteQuery(
        options: InfiniteQueryOptions<TPage, TParam>,
    ): InfiniteData<TPage, TParam> = fetchQuery(options.toQueryOptions())

    /** Like [fetchInfiniteQuery] but never throws and returns nothing (W3-10). */
    public suspend fun <TPage : Any, TParam> prefetchInfiniteQuery(options: InfiniteQueryOptions<TPage, TParam>) {
        prefetchQuery(options.toQueryOptions())
    }

    /** Cached infinite data if any, else [fetchInfiniteQuery]; [revalidateIfStale] as in [ensureQueryData] (W3-10). */
    @Suppress("UNCHECKED_CAST")
    public suspend fun <TPage : Any, TParam> ensureInfiniteQueryData(
        options: InfiniteQueryOptions<TPage, TParam>,
        revalidateIfStale: Boolean = false,
    ): InfiniteData<TPage, TParam> {
        val queryOptions = options.toQueryOptions()
        return cachedForEnsure(queryOptions, revalidateIfStale) as InfiniteData<TPage, TParam>? ?: fetchQuery(queryOptions)
    }

    /** [fetchInfiniteQuery] with [select] applied to the returned data; the cache keeps the raw pages (W2-04). */
    public suspend fun <TPage : Any, TParam, R> fetchInfiniteQuery(
        options: InfiniteQueryOptions<TPage, TParam>,
        select: (InfiniteData<TPage, TParam>) -> R,
    ): R = select(fetchInfiniteQuery(options))

    // ---- invalidation and refetching ----

    /**
     * Marks matching queries invalidated and refetches those selected by [refetchType] (B27); suspends until those
     * refetches finish. Errors are thrown only with [throwOnError] (W2-05).
     */
    public suspend fun invalidateQueries(
        filters: QueryFilters = QueryFilters(),
        refetchType: RefetchType = RefetchType.Active,
        cancelRefetch: Boolean = true,
        throwOnError: Boolean = false,
    ) {
        val matching = findQueries(filters)
        notifyManager.batch { matching.forEach { it.invalidate() } }
        val type = when (refetchType) {
            RefetchType.None -> return
            RefetchType.Active -> QueryTypeFilter.Active
            RefetchType.Inactive -> QueryTypeFilter.Inactive
            RefetchType.All -> QueryTypeFilter.All
        }
        refetch(matching.filter { QueryFilters(type = type).matches(it) }, cancelRefetch, throwOnError)
    }

    /** Invalidates queries whose key starts with [queryKey] (or equals it when [exact]). */
    public suspend fun invalidateQueries(queryKey: QueryKey, exact: Boolean = false): Unit =
        invalidateQueries(QueryFilters(queryKey = queryKey, exact = exact))

    /**
     * Refetches matching queries without invalidating them (B28). With no `type` it refetches active and inactive
     * queries (D24); disabled queries, queries without a query function ([skipToken] included) and static queries
     * with data (W2-01) are skipped. With [throwOnError] the first refetch error is thrown (W2-05).
     */
    public suspend fun refetchQueries(
        filters: QueryFilters = QueryFilters(),
        cancelRefetch: Boolean = true,
        throwOnError: Boolean = false,
    ) {
        refetch(findQueries(filters), cancelRefetch, throwOnError)
    }

    private suspend fun refetch(targets: List<Query<*>>, cancelRefetch: Boolean, throwOnError: Boolean = false) {
        val running: List<Deferred<*>> = targets
            .filter { !it.isDisabled() && it.options.hasQueryFn && !it.isStaticWithData() }
            .mapNotNull { query ->
                val deferred = query.fetch(cancelRefetch = cancelRefetch)
                // A paused (offline) fetch is not awaited, so invalidation never hangs offline.
                if (query.state.value.fetchStatus == FetchStatus.Paused) null else deferred
            }
        var firstError: Throwable? = null
        running.forEach { deferred ->
            try {
                deferred.await()
            } catch (_: CancellationException) {
                currentCoroutineContext().ensureActive() // a cancelled refetch is not an error (B16)
            } catch (e: Throwable) {
                if (firstError == null) firstError = e
            }
        }
        if (throwOnError) firstError?.let { throw it }
    }

    /**
     * Cancels running fetches of matching queries (B16). With [revert] = false the state stays as it is at cancel
     * time and only the fetch stops (`fetchStatus = idle`, W3-09); callers waiting on it get a cancellation error.
     */
    public fun cancelQueries(filters: QueryFilters = QueryFilters(), revert: Boolean = true) {
        notifyManager.batch { findQueries(filters).forEach { it.cancel(revert) } }
    }

    /** Cancels running fetches of queries matching [queryKey]. */
    public fun cancelQueries(queryKey: QueryKey, exact: Boolean = false): Unit =
        cancelQueries(QueryFilters(queryKey = queryKey, exact = exact))

    /** Removes matching queries from the cache (B29). */
    public fun removeQueries(filters: QueryFilters = QueryFilters()) {
        notifyManager.batch { findQueries(filters).forEach(queryCache::remove) }
    }

    /**
     * Puts matching queries back to their initial state and refetches the active ones (B30). With [throwOnError] the
     * first refetch error is thrown (W2-05).
     */
    public suspend fun resetQueries(filters: QueryFilters = QueryFilters(), throwOnError: Boolean = false) {
        val matching = findQueries(filters)
        notifyManager.batch { matching.forEach { it.reset() } }
        refetch(matching.filter { it.isActive() }, cancelRefetch = true, throwOnError = throwOnError)
    }

    /** Number of matching queries that are fetching (B32). */
    public fun isFetching(filters: QueryFilters = QueryFilters()): Int =
        findQueries(filters.copy(fetchStatus = FetchStatus.Fetching)).size

    /** [isFetching] as a flow. */
    public fun watchIsFetching(filters: QueryFilters = QueryFilters()): Flow<Int> =
        changes.map { isFetching(filters) }.distinctUntilChanged()

    /** Number of matching mutations that are pending (B32); finished mutations kept in the cache do not count. */
    public fun isMutating(filters: MutationFilters = MutationFilters()): Int =
        mutationCache.findAll(filters).count { it.state.value.status == MutationStatus.Pending }

    /** [isMutating] as a flow. */
    public fun watchIsMutating(filters: MutationFilters = MutationFilters()): Flow<Int> =
        changes.map { isMutating(filters) }.distinctUntilChanged()

    /** The state of every mutation matching [filters] (W3-06, TanStack `useMutationState`). */
    public fun mutationState(filters: MutationFilters = MutationFilters()): List<MutationState<*, *, *>> =
        mutationState(filters) { it.state.value }

    /** [select] applied to every mutation matching [filters], in creation order (W3-06). */
    public fun <R> mutationState(filters: MutationFilters = MutationFilters(), select: (Mutation<*, *, *>) -> R): List<R> =
        mutationCache.findAll(filters).map(select)

    /** [mutationState] as a flow; emits when the list changes (W3-06). */
    public fun <R> watchMutationState(
        filters: MutationFilters = MutationFilters(),
        select: (Mutation<*, *, *>) -> R,
    ): Flow<List<R>> = changes.map { mutationState(filters, select) }.distinctUntilChanged()

    /**
     * Runs paused mutations now if online; offline they stay paused until reconnect (B43, D33). Live paused mutations
     * already continue the moment the network is back; this also starts restored (hydrated) pending mutations, with the
     * mutation function from `setMutationDefaults` for their key (W5-03). Fire and forget.
     */
    public fun resumePausedMutations() {
        if (onlineManager.isOnline) mutationCache.resumeRestored()
    }

    /** Removes every query and every mutation. */
    public fun clear() {
        notifyManager.batch {
            queryCache.clear()
            mutationCache.clear()
        }
    }

    // ---- defaults ----

    /** Defaults (including `queryFn`) for queries whose key partially matches [queryKey] (B23, D18). */
    public fun setQueryDefaults(queryKey: QueryKey, defaults: QueryDefaults) {
        queryDefaults.removeAll { it.first == queryKey }
        queryDefaults += queryKey to defaults
    }

    /** Defaults for mutations whose key partially matches [mutationKey] (B45, D18). */
    public fun setMutationDefaults(mutationKey: QueryKey, options: MutationOptions<*, *, *>) {
        mutationDefaults.removeAll { it.first == mutationKey }
        mutationDefaults += mutationKey to options
    }

    // ---- focus and network ----

    /** Starts following focus and network: refetch on focus/reconnect (B10). Already on from creation; idempotent (D08). */
    public fun mount() {
        synchronized(lock) {
            if (managerHandles.isNotEmpty()) return
            managerHandles = listOf(
                focusManager.subscribe { focused -> if (focused) onTrigger { it.onFocus() } },
                onlineManager.subscribe { online -> if (online) onOnline() },
            )
        }
    }

    /** Stops following focus and network; idempotent. [mount] starts again. */
    public fun unmount() {
        val handles = synchronized(lock) { managerHandles.also { managerHandles = emptyList() } }
        handles.forEach { it.dispose() }
    }

    /** D26: paused mutations resume first; queries refetch on reconnect after those mutations settle. */
    private fun onOnline() {
        mutationCache.resumeRestored() // W5-03: restored mutations resume on reconnect too
        val paused = mutationCache.getAll().filter { it.state.value.isPaused }
        if (paused.isEmpty()) {
            onTrigger { it.onReconnect() }
            return
        }
        scope.launch {
            paused.forEach { it.awaitDone() }
            if (onlineManager.isOnline) onTrigger { it.onReconnect() }
        }
    }

    private fun onTrigger(action: (QueryObserver<*, *>) -> Unit) {
        if (restoringState.value) return // W5-05: no refetch while the cache is restored
        queryCache.getAll().forEach { query -> query.observersSnapshot().forEach(action) }
    }
}
