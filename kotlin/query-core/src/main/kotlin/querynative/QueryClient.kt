package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.DisposableHandle
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import java.util.concurrent.CopyOnWriteArrayList

/**
 * The server-state cache: holds every query and mutation, runs fetches and timers in [scope], and is safe to
 * call from any thread (SPEC §8–§9). One client per app is the normal use; call [mount] to follow focus and
 * network (the Compose `QueryClientProvider` does it for you).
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
) {
    private val lock = Any()
    private val queries = LinkedHashMap<QueryKey, Query<*>>()
    private val mutations = LinkedHashSet<Mutation<*, *, *>>()
    private val mutationScopes = HashMap<String, ArrayDeque<CompletableDeferred<Unit>>>()
    private val queryDefaults = CopyOnWriteArrayList<Pair<QueryKey, QueryDefaults>>()
    private val mutationDefaults = CopyOnWriteArrayList<Pair<QueryKey, MutationOptions<*, *, *>>>()
    private val changes = MutableStateFlow(0L)
    private val resumeTick = MutableStateFlow(0L)
    private var mountCount = 0
    private var managerHandles: List<DisposableHandle> = emptyList()

    // ---- internals shared with Query, observers and mutations ----

    internal fun notifyChange() = changes.update { it + 1 }

    internal fun canFetch(mode: NetworkMode): Boolean = mode == NetworkMode.Always || onlineManager.isOnline

    internal fun <T : Any> resolve(options: QueryOptions<T>): ResolvedQueryOptions<T> {
        var merged = defaultOptions.queries
        for ((prefix, defaults) in queryDefaults) {
            if (options.queryKey.startsWith(prefix)) merged = merged.mergedWith(defaults)
        }
        return ResolvedQueryOptions.from(options, merged)
    }

    @Suppress("UNCHECKED_CAST")
    internal fun <T : Any> buildQuery(options: ResolvedQueryOptions<T>): Query<T> {
        val (query, created) = synchronized(lock) {
            val existing = queries[options.queryKey]
            if (existing != null) {
                existing as Query<T> to false
            } else {
                val q = Query(this, options.queryKey, options)
                queries[options.queryKey] = q
                q to true
            }
        }
        if (created) {
            query.scheduleGc()
            notifyChange()
        }
        return query
    }

    internal fun removeQuery(query: Query<*>) {
        val removed = synchronized(lock) {
            if (queries[query.queryKey] === query) {
                queries.remove(query.queryKey)
                true
            } else {
                false
            }
        }
        if (removed) {
            query.destroy()
            notifyChange()
        }
    }

    private fun queryFor(key: QueryKey): Query<*>? = synchronized(lock) { queries[key] }

    @Suppress("UNCHECKED_CAST")
    internal fun <TData, TVariables, TContext> buildMutation(
        options: MutationOptions<TData, TVariables, TContext>,
        variables: TVariables,
    ): Mutation<TData, TVariables, TContext> {
        var merged = MutationOptions<TData, TVariables, TContext>(
            retry = defaultOptions.mutations.retry,
            retryDelay = defaultOptions.mutations.retryDelay,
            networkMode = defaultOptions.mutations.networkMode,
        )
        val key = options.mutationKey
        if (key != null) {
            for ((prefix, defaults) in mutationDefaults) {
                if (key.startsWith(prefix)) merged = merged.mergedWith(defaults as MutationOptions<TData, TVariables, TContext>)
            }
        }
        merged = merged.mergedWith(options)
        val mutation = synchronized(lock) {
            val turn = CompletableDeferred<Unit>()
            val scopeId = merged.scope
            if (scopeId == null) {
                turn.complete(Unit)
            } else {
                val queue = mutationScopes.getOrPut(scopeId) { ArrayDeque() }
                queue.addLast(turn)
                if (queue.size == 1) turn.complete(Unit)
            }
            Mutation(this, merged, variables, resumeTick.value, turn).also { mutations += it }
        }
        notifyChange()
        return mutation
    }

    internal fun finishMutation(mutation: Mutation<*, *, *>, scopeId: String?, turn: CompletableDeferred<Unit>) {
        synchronized(lock) {
            mutations -= mutation
            if (scopeId != null) {
                val queue = mutationScopes[scopeId]
                if (queue != null) {
                    queue.remove(turn)
                    if (queue.isEmpty()) mutationScopes.remove(scopeId) else queue.first().complete(Unit)
                }
            }
        }
        notifyChange()
    }

    internal suspend fun awaitMutationContinue(resumeTickAtStart: Long) {
        combine(onlineManager.flow, resumeTick) { online, tick -> online || tick > resumeTickAtStart }.first { it }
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

    /** Cached data for [queryKey], or null; never fetches (B24). */
    @Suppress("UNCHECKED_CAST")
    public fun <T : Any> getQueryData(queryKey: QueryKey): T? = queryFor(queryKey)?.state?.value?.data as T?

    /** Cached state for [queryKey], or null. */
    @Suppress("UNCHECKED_CAST")
    public fun <T : Any> getQueryState(queryKey: QueryKey): QueryState<T>? =
        queryFor(queryKey)?.state?.value as QueryState<T>?

    /**
     * Writes data now (B25): creates the query if missing; [updater] gets the old data; returning null leaves
     * the query unchanged. Returns the data now in the cache.
     */
    @Suppress("UNCHECKED_CAST")
    public fun <T : Any> setQueryData(queryKey: QueryKey, updatedAt: Long? = null, updater: (T?) -> T?): T? {
        val existing = queryFor(queryKey) as Query<T>?
        val next = updater(existing?.state?.value?.data) ?: return existing?.state?.value?.data
        val query = existing ?: buildQuery(resolve(QueryOptions<T>(queryKey)))
        query.setData(next, updatedAt ?: clock.now())
        return next
    }

    /** Every query matching [filters]. */
    public fun findQueries(filters: QueryFilters = QueryFilters()): List<Query<*>> {
        val all = synchronized(lock) { queries.values.toList() }
        return all.filter(filters::matches)
    }

    /** Returns cached data if fresh, else fetches (deduplicated) and returns it or throws (B26). */
    public suspend fun <T : Any> fetchQuery(options: QueryOptions<T>): T {
        val resolved = resolve(options)
        val query = buildQuery(resolved)
        val s = query.state.value
        val data = s.data
        if (data != null && !isStaleByTime(s, resolved.staleTime, clock.now())) return data
        return query.fetch(resolved).await()
    }

    /** Like [fetchQuery] but never throws and returns nothing. */
    public suspend fun <T : Any> prefetchQuery(options: QueryOptions<T>) {
        try {
            fetchQuery(options)
        } catch (_: Exception) {
            currentCoroutineContext().ensureActive()
        }
    }

    /** Cached data if any (fresh or not), else fetches it. */
    public suspend fun <T : Any> ensureQueryData(options: QueryOptions<T>): T =
        getQueryData(options.queryKey) ?: fetchQuery(options)

    /** Loads the first page of an infinite query if not fresh; returns the data. */
    public suspend fun <TPage : Any, TParam> fetchInfiniteQuery(
        options: InfiniteQueryOptions<TPage, TParam>,
    ): InfiniteData<TPage, TParam> = fetchQuery(options.toQueryOptions())

    // ---- invalidation and refetching ----

    /**
     * Marks matching queries invalidated and refetches those selected by [refetchType] (B27); suspends until those
     * refetches finish. Errors are not thrown.
     */
    public suspend fun invalidateQueries(
        filters: QueryFilters = QueryFilters(),
        refetchType: RefetchType = RefetchType.Active,
        cancelRefetch: Boolean = true,
    ) {
        val matching = findQueries(filters)
        matching.forEach { it.invalidate() }
        val type = when (refetchType) {
            RefetchType.None -> return
            RefetchType.Active -> QueryTypeFilter.Active
            RefetchType.Inactive -> QueryTypeFilter.Inactive
            RefetchType.All -> QueryTypeFilter.All
        }
        refetch(matching.filter { QueryFilters(type = type).matches(it) }, cancelRefetch)
    }

    /** Invalidates queries whose key starts with [queryKey] (or equals it when [exact]). */
    public suspend fun invalidateQueries(queryKey: QueryKey, exact: Boolean = false): Unit =
        invalidateQueries(QueryFilters(queryKey = queryKey, exact = exact))

    /** Refetches matching queries (active by default) without invalidating them (B28). */
    public suspend fun refetchQueries(
        filters: QueryFilters = QueryFilters(type = QueryTypeFilter.Active),
        cancelRefetch: Boolean = true,
    ) {
        refetch(findQueries(filters), cancelRefetch)
    }

    private suspend fun refetch(targets: List<Query<*>>, cancelRefetch: Boolean) {
        val running: List<Deferred<*>> = targets
            .filter { !it.isDisabled() }
            .mapNotNull { query ->
                val deferred = query.fetch(cancelRefetch = cancelRefetch)
                // A paused (offline) fetch is not awaited, so invalidation never hangs offline.
                if (query.state.value.fetchStatus == FetchStatus.Paused) null else deferred
            }
        running.forEach { it.join() }
    }

    /** Cancels running fetches of matching queries (B16). */
    public fun cancelQueries(filters: QueryFilters = QueryFilters()) {
        findQueries(filters).forEach { it.cancel() }
    }

    /** Cancels running fetches of queries matching [queryKey]. */
    public fun cancelQueries(queryKey: QueryKey, exact: Boolean = false): Unit =
        cancelQueries(QueryFilters(queryKey = queryKey, exact = exact))

    /** Removes matching queries from the cache (B29). */
    public fun removeQueries(filters: QueryFilters = QueryFilters()) {
        findQueries(filters).forEach(::removeQuery)
    }

    /** Puts matching queries back to their initial state and refetches the active ones (B30). */
    public suspend fun resetQueries(filters: QueryFilters = QueryFilters()) {
        val matching = findQueries(filters)
        matching.forEach { it.reset() }
        refetch(matching.filter { it.isActive() }, cancelRefetch = true)
    }

    /** Number of matching queries that are fetching (B32). */
    public fun isFetching(filters: QueryFilters = QueryFilters()): Int =
        findQueries(filters.copy(fetchStatus = FetchStatus.Fetching)).size

    /** [isFetching] as a flow. */
    public fun watchIsFetching(filters: QueryFilters = QueryFilters()): Flow<Int> =
        changes.map { isFetching(filters) }.distinctUntilChanged()

    /** Number of matching mutations that are pending (B32). */
    public fun isMutating(filters: MutationFilters = MutationFilters()): Int {
        val all = synchronized(lock) { mutations.toList() }
        return all.count { it.state.value.status == MutationStatus.Pending && filters.matches(it) }
    }

    /** [isMutating] as a flow. */
    public fun watchIsMutating(filters: MutationFilters = MutationFilters()): Flow<Int> =
        changes.map { isMutating(filters) }.distinctUntilChanged()

    /** Runs paused (offline) mutations now (B43). */
    public fun resumePausedMutations() {
        resumeTick.update { it + 1 }
    }

    /** Removes every query and forgets every mutation. */
    public fun clear() {
        removeQueries()
        synchronized(lock) { mutations.clear() }
        notifyChange()
    }

    // ---- defaults ----

    /** Defaults (including `queryFn`) for queries whose key starts with [queryKey] (B23). */
    public fun setQueryDefaults(queryKey: QueryKey, defaults: QueryDefaults) {
        queryDefaults.removeAll { it.first == queryKey }
        queryDefaults += queryKey to defaults
    }

    /** Defaults for mutations whose key starts with [mutationKey] (B45). */
    public fun setMutationDefaults(mutationKey: QueryKey, options: MutationOptions<*, *, *>) {
        mutationDefaults.removeAll { it.first == mutationKey }
        mutationDefaults += mutationKey to options
    }

    // ---- focus and network ----

    /** Starts following focus and network: refetch on focus/reconnect (B10). Counted; pair with [unmount]. */
    public fun mount() {
        synchronized(lock) {
            if (mountCount++ > 0) return
            managerHandles = listOf(
                focusManager.addListener { focused -> if (focused) onTrigger { it.onFocus() } },
                onlineManager.addListener { online -> if (online) onTrigger { it.onReconnect() } },
            )
        }
    }

    /** Stops following focus and network once every [mount] is matched. */
    public fun unmount() {
        val handles = synchronized(lock) {
            if (mountCount == 0 || --mountCount > 0) return
            managerHandles.also { managerHandles = emptyList() }
        }
        handles.forEach { it.dispose() }
    }

    private fun onTrigger(action: (QueryObserver<*, *>) -> Unit) {
        val all = synchronized(lock) { queries.values.toList() }
        all.forEach { query -> query.observersSnapshot().forEach(action) }
    }
}
