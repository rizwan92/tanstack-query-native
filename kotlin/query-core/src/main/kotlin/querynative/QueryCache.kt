package querynative

/** What changed in a query (W3-02): the `action` of a [QueryCacheEvent.Updated] event. */
public enum class QueryAction {
    /** A fetch started. */
    Fetch,

    /** A fetch succeeded, or data was written (`setQueryData`). */
    Success,

    /** A fetch failed. */
    Error,

    /** An attempt failed and a retry may follow. */
    Failed,

    /** A fetch paused (offline or unfocused retry). */
    Pause,

    /** A paused fetch continued. */
    Continue,

    /** The query was invalidated. */
    Invalidate,

    /** The state was replaced: reset, or a cancel that reverted or stopped the fetch. */
    SetState,
}

/** An event of the [QueryCache] (W3-02); every event carries its [query]. */
public sealed class QueryCacheEvent {
    /** The query the event is about. */
    public abstract val query: Query<*>

    /** A query was added to the cache. */
    public data class Added(override val query: Query<*>) : QueryCacheEvent()

    /** A query was removed from the cache. */
    public data class Removed(override val query: Query<*>) : QueryCacheEvent()

    /** The query's state changed by [action]. */
    public data class Updated(override val query: Query<*>, val action: QueryAction) : QueryCacheEvent()

    /** An observer started watching the query. */
    public data class ObserverAdded(override val query: Query<*>, val observer: QueryObserver<*, *>) : QueryCacheEvent()

    /** An observer stopped watching the query. */
    public data class ObserverRemoved(override val query: Query<*>, val observer: QueryObserver<*, *>) : QueryCacheEvent()

    /** An observer's result changed. */
    public data class ObserverResultsUpdated(override val query: Query<*>, val observer: QueryObserver<*, *>) : QueryCacheEvent()

    /** An observer was given new options. */
    public data class ObserverOptionsUpdated(override val query: Query<*>, val observer: QueryObserver<*, *>) : QueryCacheEvent()
}

/**
 * Holds every query of one client (W3-01): `client.queryCache`. Pass one to the client to get the cache-level
 * callbacks (W3-03), which run once per fetch outcome after the state is written and before observers are notified:
 * `QueryClient(queryCache = QueryCache(onError = { error, query -> log(error) }))`. One cache belongs to one client.
 */
public class QueryCache(
    /** Runs after every successful fetch with the data and the query. */
    public val onSuccess: ((data: Any, query: Query<*>) -> Unit)? = null,
    /** Runs after every failed fetch (not a cancel) with the error and the query. */
    public val onError: ((error: Throwable, query: Query<*>) -> Unit)? = null,
    /** Runs after every fetch outcome with the data (null on error), the error (null on success) and the query. */
    public val onSettled: ((data: Any?, error: Throwable?, query: Query<*>) -> Unit)? = null,
) : Subscribable<(QueryCacheEvent) -> Unit>() {
    private val lock = Any()
    private val queries = LinkedHashMap<String, Query<*>>()

    @Volatile
    private var owner: QueryClient? = null

    internal val client: QueryClient get() = checkNotNull(owner) { "This QueryCache is not attached to a QueryClient" }

    internal fun attach(client: QueryClient) {
        synchronized(lock) {
            require(owner == null || owner === client) { "A QueryCache belongs to one QueryClient" }
            owner = client
        }
    }

    /** The query for [options] (its key and hash), created with the client's defaults when missing. */
    public fun <T : Any> build(options: QueryOptions<T>): Query<T> = buildResolved(client.resolve(options))

    @Suppress("UNCHECKED_CAST")
    internal fun <T : Any> buildResolved(
        options: ResolvedQueryOptions<T>,
        initialState: QueryState<T>? = null,
        infinite: Boolean = false,
    ): Query<T> {
        val (query, created) = synchronized(lock) {
            val existing = queries[options.queryHash]
            if (existing != null) {
                existing as Query<T> to false
            } else {
                val q = Query(client, options.queryKey, options, initialState, infinite)
                queries[options.queryHash] = q
                q to true
            }
        }
        if (created) {
            query.scheduleGc()
            notify(QueryCacheEvent.Added(query))
            client.notifyChange()
        }
        return query
    }

    /** The query stored under [queryHash], or null. */
    public fun get(queryHash: String): Query<*>? = synchronized(lock) { queries[queryHash] }

    /** Every query, in insertion order. */
    public fun getAll(): List<Query<*>> = synchronized(lock) { queries.values.toList() }

    /** The first query matching [filters]; the key matches exactly unless `exact = false` is given. */
    public fun find(filters: QueryFilters): Query<*>? {
        val f = if (filters.exact == null) filters.copy(exact = true) else filters
        return getAll().firstOrNull(f::matches)
    }

    /** Every query matching [filters] (prefix key match by default). */
    public fun findAll(filters: QueryFilters = QueryFilters()): List<Query<*>> = getAll().filter(filters::matches)

    /**
     * Removes [query] if it is still the cached instance for its hash (otherwise a no-op): its fetch is cancelled and
     * its observers move to a fresh entry (B29). Sends [QueryCacheEvent.Removed].
     */
    public fun remove(query: Query<*>) {
        val removed = synchronized(lock) {
            if (queries[query.queryHash] === query) {
                queries.remove(query.queryHash)
                true
            } else {
                false
            }
        }
        if (!removed) return
        notify(QueryCacheEvent.Removed(query))
        query.destroy()
        client.notifyChange()
    }

    /** Removes every query. */
    public fun clear() {
        client.notifyManager.batch { getAll().forEach(::remove) }
    }

    /** Sends [event] to every listener; a throwing listener is reported to the client's error handler. */
    public fun notify(event: QueryCacheEvent) {
        currentListeners.forEach { listener ->
            try {
                listener(event)
            } catch (e: Exception) {
                owner?.errorHandler?.invoke(e)
            }
        }
    }
}
