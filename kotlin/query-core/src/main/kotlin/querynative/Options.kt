package querynative

import kotlin.math.min
import kotlin.math.pow
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

/**
 * When a trigger (mount, focus, reconnect) refetches: only stale data ([IfStale]), [Always], [Never], or a function
 * of the query: `RefetchMode { query -> if (query.state.value.isInvalidated) RefetchMode.Always else RefetchMode.Never }`.
 */
public sealed class RefetchMode {
    /** Refetch when the data is stale (the default; TanStack `true`). */
    public data object IfStale : RefetchMode()

    /** Always refetch (TanStack `"always"`). */
    public data object Always : RefetchMode()

    /** Never refetch (TanStack `false`). */
    public data object Never : RefetchMode()

    /** Decided by [compute] each time the trigger fires (W2-02). */
    public class Computed internal constructor(
        /** Returns the mode for this query. */
        public val compute: (Query<*>) -> RefetchMode,
    ) : RefetchMode()

    /** Factories. */
    public companion object {
        /** A mode computed from the query each time it is checked (W2-02). */
        public operator fun invoke(compute: (Query<*>) -> RefetchMode): RefetchMode = Computed(compute)
    }
}

/** [this] with every [RefetchMode.Computed] evaluated for [query]. */
internal fun RefetchMode.resolve(query: Query<*>): RefetchMode {
    var mode = this
    while (mode is RefetchMode.Computed) mode = mode.compute(query)
    return mode
}

/**
 * How long data stays fresh (W2-01): a duration (`StaleTime(5.minutes)`), [Infinite] (stale only by invalidation),
 * [Static] (never stale, not even after invalidation), or a function of the query (`StaleTime { query -> ... }`).
 */
public sealed class StaleTime {
    /** Fresh for [duration] after the last data write. */
    public data class Fixed(
        /** The fresh period; `Duration.INFINITE` = stale only by invalidation. */
        val duration: Duration,
    ) : StaleTime() {
        init {
            requireNonNegative(duration, "staleTime")
        }
    }

    /** Never stale while it has data, even after `invalidateQueries`; `refetchQueries` skips it. */
    public data object Static : StaleTime()

    /** Computed from the query each time staleness is checked (W2-01). */
    public class Computed internal constructor(
        /** Returns the stale time for this query. */
        public val compute: (Query<*>) -> StaleTime,
    ) : StaleTime()

    /** Factories and constants. */
    public companion object {
        /** Stale at once (the default). */
        public val Zero: StaleTime = Fixed(Duration.ZERO)

        /** Stale only by invalidation. */
        public val Infinite: StaleTime = Fixed(Duration.INFINITE)

        /** Fresh for [duration]; a negative duration is rejected (W2-15). */
        public operator fun invoke(duration: Duration): StaleTime = Fixed(duration)

        /** A stale time computed from the query each time it is checked. */
        public operator fun invoke(compute: (Query<*>) -> StaleTime): StaleTime = Computed(compute)
    }
}

/** [this] with every [StaleTime.Computed] evaluated for [query]. */
internal fun StaleTime.resolve(query: Query<*>): StaleTime {
    var time = this
    while (time is StaleTime.Computed) time = time.compute(query)
    return time
}

/** W2-15: durations must not be negative. */
internal fun requireNonNegative(duration: Duration?, name: String) {
    require(duration == null || !duration.isNegative()) { "$name must not be negative, got $duration" }
}

/** How fetches react to the network state. */
public enum class NetworkMode {
    /** Offline fetches pause (`FetchStatus.Paused`) and continue on reconnect. */
    Online,

    /** Ignore the network state. */
    Always,

    /** The first attempt runs even offline; retries pause until the network is back (W2-07). */
    OfflineFirst,
}

/** Which page an infinite-query fetch is loading. */
public enum class FetchDirection {
    /** The next page (or a full refetch). */
    Forward,

    /** The previous page. */
    Backward,
}

/** Decides whether to retry after a failure. [shouldRetry] gets how many attempts failed before this one. */
public fun interface RetryPolicy {
    /** True to retry; [failureCount] is the number of earlier failed attempts (0 on the first failure). */
    public fun shouldRetry(failureCount: Int, error: Throwable): Boolean

    /** Ready-made policies. */
    public companion object {
        /** Never retry. */
        public val Never: RetryPolicy = RetryPolicy { _, _ -> false }

        /** Retry forever (TanStack `retry: true`, W2-09). */
        public val Always: RetryPolicy = RetryPolicy { _, _ -> true }

        /** Retry up to [count] times. */
        public fun times(count: Int): RetryPolicy = RetryPolicy { failures, _ -> failures < count }
    }
}

/** Delay before retry [attempt] (0-based). */
public fun interface RetryDelay {
    /** Delay before retry number [attempt] (0 = first retry). */
    public fun delayFor(attempt: Int, error: Throwable): Duration

    /** Ready-made delays. */
    public companion object {
        /** `min(1000 * 2^attempt, 30000)` ms. */
        public val Exponential: RetryDelay = RetryDelay { attempt, _ ->
            min(1000.0 * 2.0.pow(attempt), 30_000.0).toLong().milliseconds
        }

        /** The same delay every time; a negative delay is rejected (W2-15). */
        public fun fixed(delay: Duration): RetryDelay {
            requireNonNegative(delay, "retryDelay")
            return RetryDelay { _, _ -> delay }
        }
    }
}

/** Query and mutation metadata (W2-06): free-form values passed through to functions, hooks and filters. */
public typealias QueryMeta = Map<String, Any?>

/**
 * Stand-in query function that never runs (W2-03, TanStack `skipToken`): `QueryOptions(key, queryFn = skipToken)`.
 * The query is disabled: it never fetches by itself, nor on invalidate, reset or `refetchQueries`; `fetchQuery`
 * returns fresh cached data or fails with [MissingQueryFunctionException].
 */
public val skipToken: suspend (QueryFunctionContext) -> Nothing = { throw MissingQueryFunctionException(it.queryKey) }

internal fun isSkipToken(fn: Any?): Boolean = fn != null && fn === skipToken

/**
 * What a query function receives (W2-06): the [client], the [queryKey], the query's [meta] and, for infinite
 * queries, the page direction ([PageContext] adds the page param).
 */
public open class QueryFunctionContext internal constructor(
    /** The client running the fetch. */
    public val client: QueryClient,
    /** Key of the query being fetched. */
    public val queryKey: QueryKey,
    /** The query's `meta`, or null. */
    public val meta: QueryMeta?,
    /** Direction for infinite-query page fetches; null for normal queries. */
    public open val direction: FetchDirection?,
    internal val previousData: Any?,
    /** Shared by every attempt of one fetch, so a retry can continue where the last attempt stopped. */
    internal val fetchScratch: FetchScratch = FetchScratch(),
)

/**
 * Per-fetch memory shared by the attempts of one fetch (used by infinite refetches). [owner] is the query running
 * the fetch, so a streamed query function can write to it while this fetch is current (W6-01).
 */
internal class FetchScratch(val owner: Query<*>? = null) {
    @Volatile
    var value: Any? = null
}

/**
 * Query options without a data type; used for client defaults and [QueryClient.setQueryDefaults].
 * Null fields are unset and fall through to the next level. An option and its `…Fn` form are one setting: a level
 * that sets either replaces both, and within one level the `…Fn` form wins.
 */
public data class QueryDefaults(
    /** Default query function for matching keys; [skipToken] disables them. */
    val queryFn: (suspend (QueryFunctionContext) -> Any)? = null,
    /** How long data stays fresh. */
    val staleTime: StaleTime? = null,
    /** How long an inactive query stays cached. */
    val gcTime: Duration? = null,
    /** False: never fetch automatically. */
    val enabled: Boolean? = null,
    /** [enabled] as a function of the query, checked each time (W2-02). */
    val enabledFn: ((Query<*>) -> Boolean)? = null,
    /** Retry policy. */
    val retry: RetryPolicy? = null,
    /** Delay between retries. */
    val retryDelay: RetryDelay? = null,
    /** False: a new observer does not refetch a query in `error` (W2-10). */
    val retryOnMount: Boolean? = null,
    /** Refetch rule when an observer subscribes. */
    val refetchOnMount: RefetchMode? = null,
    /** Refetch rule when the app is focused. */
    val refetchOnFocus: RefetchMode? = null,
    /** Refetch rule when the network comes back. */
    val refetchOnReconnect: RefetchMode? = null,
    /** Poll interval while observed. */
    val refetchInterval: Duration? = null,
    /** [refetchInterval] as a function of the query (null = no polling), checked on every update (W2-02). */
    val refetchIntervalFn: ((Query<*>) -> Duration?)? = null,
    /** True: keep polling while the app is unfocused (W2-16). */
    val refetchIntervalInBackground: Boolean? = null,
    /** Network mode. */
    val networkMode: NetworkMode? = null,
    /** Cancel the running fetch when the last observer leaves (D20). */
    val cancelOnUnsubscribe: Boolean? = null,
    /** True: imperative calls and adapters throw the error instead of only returning it (W2-05). */
    val throwOnError: Boolean? = null,
    /** [throwOnError] as a function of the error and the query (W2-05). */
    val throwOnErrorFn: ((error: Throwable, query: Query<*>) -> Boolean)? = null,
    /** False: always keep the new data instance (W2-13). Default true. */
    val structuralSharing: Boolean? = null,
    /** Custom sharing: `(oldData, newData) -> data to store` (W2-13). */
    val structuralSharingFn: ((oldData: Any?, newData: Any) -> Any)? = null,
    /** How keys are turned into a [Query.queryHash] (W2-14). Queries with the same hash are one entry. */
    val queryKeyHashFn: ((QueryKey) -> String)? = null,
    /** Free-form metadata, readable as [Query.meta] and in the query function context (W2-06). */
    val meta: QueryMeta? = null,
    /** Which result changes notify observers (W3-14). Default [NotifyOnChangeProps.All]. */
    val notifyOnChangeProps: NotifyOnChangeProps? = null,
    /** Wraps the query function to read from or write to storage (W5-04); `networkMode` then defaults to `offlineFirst`. */
    val persister: QueryPersister<Any>? = null,
) {
    init {
        requireNonNegative(gcTime, "gcTime")
        requireNonNegative(refetchInterval, "refetchInterval")
    }

    /** These defaults overridden by every non-null field of [other]. */
    public fun mergedWith(other: QueryDefaults): QueryDefaults {
        val enabledSet = other.enabled != null || other.enabledFn != null
        val intervalSet = other.refetchInterval != null || other.refetchIntervalFn != null
        val throwSet = other.throwOnError != null || other.throwOnErrorFn != null
        val sharingSet = other.structuralSharing != null || other.structuralSharingFn != null
        return QueryDefaults(
            queryFn = other.queryFn ?: queryFn,
            staleTime = other.staleTime ?: staleTime,
            gcTime = other.gcTime ?: gcTime,
            enabled = if (enabledSet) other.enabled else enabled,
            enabledFn = if (enabledSet) other.enabledFn else enabledFn,
            retry = other.retry ?: retry,
            retryDelay = other.retryDelay ?: retryDelay,
            retryOnMount = other.retryOnMount ?: retryOnMount,
            refetchOnMount = other.refetchOnMount ?: refetchOnMount,
            refetchOnFocus = other.refetchOnFocus ?: refetchOnFocus,
            refetchOnReconnect = other.refetchOnReconnect ?: refetchOnReconnect,
            refetchInterval = if (intervalSet) other.refetchInterval else refetchInterval,
            refetchIntervalFn = if (intervalSet) other.refetchIntervalFn else refetchIntervalFn,
            refetchIntervalInBackground = other.refetchIntervalInBackground ?: refetchIntervalInBackground,
            networkMode = other.networkMode ?: networkMode,
            cancelOnUnsubscribe = other.cancelOnUnsubscribe ?: cancelOnUnsubscribe,
            throwOnError = if (throwSet) other.throwOnError else throwOnError,
            throwOnErrorFn = if (throwSet) other.throwOnErrorFn else throwOnErrorFn,
            structuralSharing = if (sharingSet) other.structuralSharing else structuralSharing,
            structuralSharingFn = if (sharingSet) other.structuralSharingFn else structuralSharingFn,
            queryKeyHashFn = other.queryKeyHashFn ?: queryKeyHashFn,
            meta = other.meta ?: meta,
            notifyOnChangeProps = other.notifyOnChangeProps ?: notifyOnChangeProps,
            persister = other.persister ?: persister,
        )
    }

    /** [options] with every unset field taken from these defaults (W3-08 `defaultQueryOptions`). */
    @Suppress("UNCHECKED_CAST")
    internal fun <T : Any> applyTo(options: QueryOptions<T>): QueryOptions<T> {
        val m = mergedWith(options.asDefaults())
        return options.copy(
            queryFn = m.queryFn as (suspend (QueryFunctionContext) -> T)?,
            staleTime = m.staleTime,
            gcTime = m.gcTime,
            enabled = m.enabled,
            enabledFn = m.enabledFn,
            retry = m.retry,
            retryDelay = m.retryDelay,
            retryOnMount = m.retryOnMount,
            refetchOnMount = m.refetchOnMount,
            refetchOnFocus = m.refetchOnFocus,
            refetchOnReconnect = m.refetchOnReconnect,
            refetchInterval = m.refetchInterval,
            refetchIntervalFn = m.refetchIntervalFn,
            refetchIntervalInBackground = m.refetchIntervalInBackground,
            networkMode = m.networkMode ?: if (m.persister != null) NetworkMode.OfflineFirst else null, // W5-04
            cancelOnUnsubscribe = m.cancelOnUnsubscribe,
            throwOnError = m.throwOnError,
            throwOnErrorFn = m.throwOnErrorFn,
            structuralSharing = m.structuralSharing,
            structuralSharingFn = m.structuralSharingFn as ((T?, T) -> T)?,
            queryKeyHashFn = m.queryKeyHashFn,
            meta = m.meta,
            notifyOnChangeProps = m.notifyOnChangeProps,
            persister = m.persister as QueryPersister<T>?,
        )
    }
}

/** Client-wide defaults for queries and mutations. */
public data class DefaultOptions(
    /** Defaults for every query. */
    val queries: QueryDefaults = QueryDefaults(),
    /** Defaults for every mutation. */
    val mutations: MutationDefaults = MutationDefaults(),
    /** Defaults for every [dehydrate] call of this client (W5-01); the call's own options win. */
    val dehydrate: DehydrateOptions = DehydrateOptions(),
    /** Defaults for every [hydrate] call into this client (W5-02); the call's own options win. */
    val hydrate: HydrateOptions = HydrateOptions(),
)

/**
 * Options for one query. Null fields use the defaults (SPEC §4). The query function can be passed as a
 * trailing lambda: `QueryOptions(queryKeyOf("todos"), staleTime = StaleTime(1.minutes)) { api.todos() }`.
 * An option and its `…Fn` form are one setting; when both are given the `…Fn` form wins.
 */
public data class QueryOptions<T : Any>(
    /** The key. */
    val queryKey: QueryKey,
    /** How long data stays fresh: a duration, [StaleTime.Infinite], [StaleTime.Static] or a function. Default 0. */
    val staleTime: StaleTime? = null,
    /** How long an inactive query stays cached; `Duration.INFINITE` = forever. Default 5 min. */
    val gcTime: Duration? = null,
    /** False: never fetch automatically; `refetch()` still works. Default true. */
    val enabled: Boolean? = null,
    /** [enabled] as a function of the query, checked each time (W2-02). */
    val enabledFn: ((Query<T>) -> Boolean)? = null,
    /** Retry policy. Default 3 retries. */
    val retry: RetryPolicy? = null,
    /** Delay between retries. Default [RetryDelay.Exponential]. */
    val retryDelay: RetryDelay? = null,
    /** False: a new observer does not refetch a query in `error` (W2-10). Default true. */
    val retryOnMount: Boolean? = null,
    /** Refetch rule on subscribe. Default [RefetchMode.IfStale]. */
    val refetchOnMount: RefetchMode? = null,
    /** Refetch rule on focus. Default [RefetchMode.IfStale]. */
    val refetchOnFocus: RefetchMode? = null,
    /** Refetch rule on reconnect. Default [RefetchMode.IfStale]. */
    val refetchOnReconnect: RefetchMode? = null,
    /** Poll interval while the query has observers. Default off. */
    val refetchInterval: Duration? = null,
    /** [refetchInterval] as a function of the query (null = no polling), checked on every update (W2-02). */
    val refetchIntervalFn: ((Query<T>) -> Duration?)? = null,
    /** True: keep polling while the app is unfocused (W2-16). Default false. */
    val refetchIntervalInBackground: Boolean? = null,
    /** Network mode. Default [NetworkMode.Online]. */
    val networkMode: NetworkMode? = null,
    /**
     * Default false: when the last observer leaves, the running attempt finishes but no retry starts (D20).
     * True: the running fetch is cancelled and the query reverts (B16).
     */
    val cancelOnUnsubscribe: Boolean? = null,
    /** Written to the cache as real data when the query has none. */
    val initialData: T? = null,
    /** [initialData] as a function, called once when it is used (W2-02). */
    val initialDataFn: (() -> T?)? = null,
    /** Clock time (ms) [initialData] was fetched; default: now. */
    val initialDataUpdatedAt: Long? = null,
    /** [initialDataUpdatedAt] as a function, called when the initial data is used (W2-02). */
    val initialDataUpdatedAtFn: (() -> Long?)? = null,
    /**
     * Shown while pending, never cached. Receives this observer's previous data and the query it came from
     * (W2-12): `placeholderData = { previous, _ -> previous }` keeps the previous data while the key changes.
     */
    val placeholderData: ((previousData: T?, previousQuery: Query<T>?) -> T?)? = null,
    /** True: imperative calls and adapters throw the error instead of only returning it (W2-05). Default false. */
    val throwOnError: Boolean? = null,
    /** [throwOnError] as a function of the error and the query (W2-05). */
    val throwOnErrorFn: ((error: Throwable, query: Query<T>) -> Boolean)? = null,
    /** False: always store the new data instance; default true keeps equal old data (W2-13). */
    val structuralSharing: Boolean? = null,
    /** Custom sharing: `(oldData, newData) -> data to store` (W2-13). */
    val structuralSharingFn: ((oldData: T?, newData: T) -> T)? = null,
    /** How the key is turned into [Query.queryHash] (W2-14). Default [hashQueryKey]. */
    val queryKeyHashFn: ((QueryKey) -> String)? = null,
    /** Free-form metadata, readable as [Query.meta] and in the query function context (W2-06). */
    val meta: QueryMeta? = null,
    /** Which result changes notify observers (W3-14). Default [NotifyOnChangeProps.All]. */
    val notifyOnChangeProps: NotifyOnChangeProps? = null,
    /** The cache id to use instead of hashing the key (TanStack `queryHash`, W3-01). */
    val queryHash: String? = null,
    /** Wraps [queryFn] to read from or write to storage (W5-04); `networkMode` then defaults to `offlineFirst`. */
    val persister: QueryPersister<T>? = null,
    /** Fetches the data; may come from [QueryClient.setQueryDefaults] instead. [skipToken] disables the query. */
    val queryFn: (suspend (QueryFunctionContext) -> T)? = null,
) : QueriesItem {
    init {
        requireNonNegative(gcTime, "gcTime")
        requireNonNegative(refetchInterval, "refetchInterval")
    }

    @Suppress("UNCHECKED_CAST")
    internal fun asDefaults(): QueryDefaults = QueryDefaults(
        queryFn = queryFn,
        staleTime = staleTime,
        gcTime = gcTime,
        enabled = enabled,
        enabledFn = enabledFn as ((Query<*>) -> Boolean)?,
        retry = retry,
        retryDelay = retryDelay,
        retryOnMount = retryOnMount,
        refetchOnMount = refetchOnMount,
        refetchOnFocus = refetchOnFocus,
        refetchOnReconnect = refetchOnReconnect,
        refetchInterval = refetchInterval,
        refetchIntervalFn = refetchIntervalFn as ((Query<*>) -> Duration?)?,
        refetchIntervalInBackground = refetchIntervalInBackground,
        networkMode = networkMode,
        cancelOnUnsubscribe = cancelOnUnsubscribe,
        throwOnError = throwOnError,
        throwOnErrorFn = throwOnErrorFn as ((Throwable, Query<*>) -> Boolean)?,
        structuralSharing = structuralSharing,
        structuralSharingFn = structuralSharingFn as ((Any?, Any) -> Any)?,
        queryKeyHashFn = queryKeyHashFn,
        meta = meta,
        notifyOnChangeProps = notifyOnChangeProps,
        persister = persister as QueryPersister<Any>?,
    )
}

/** Options after merging defaults: every value is set. Function options are evaluated by the `…For` methods. */
internal class ResolvedQueryOptions<T : Any>(
    val queryKey: QueryKey,
    val queryHash: String,
    val queryFn: suspend (QueryFunctionContext) -> T,
    val hasQueryFn: Boolean,
    val staleTime: StaleTime,
    val gcTime: Duration,
    private val enabled: Boolean,
    private val enabledFn: ((Query<T>) -> Boolean)?,
    val retry: RetryPolicy,
    val retryDelay: RetryDelay,
    val retryOnMount: Boolean,
    val refetchOnMount: RefetchMode,
    val refetchOnFocus: RefetchMode,
    val refetchOnReconnect: RefetchMode,
    private val refetchInterval: Duration?,
    private val refetchIntervalFn: ((Query<T>) -> Duration?)?,
    val refetchIntervalInBackground: Boolean,
    val networkMode: NetworkMode,
    val cancelOnUnsubscribe: Boolean,
    private val initialData: T?,
    private val initialDataFn: (() -> T?)?,
    private val initialDataUpdatedAt: Long?,
    private val initialDataUpdatedAtFn: (() -> Long?)?,
    val placeholderData: ((T?, Query<T>?) -> T?)?,
    private val throwOnError: Boolean,
    private val throwOnErrorFn: ((Throwable, Query<T>) -> Boolean)?,
    private val structuralSharing: Boolean,
    private val structuralSharingFn: ((T?, T) -> T)?,
    val meta: QueryMeta?,
    val notifyOnChangeProps: NotifyOnChangeProps,
    /** W5-04: wraps [queryFn]; null = call it directly. */
    val persister: QueryPersister<T>? = null,
    /** W5-02: built by an infinite query (its query function loads pages). */
    val isInfinite: Boolean = false,
) {
    /** Runs the query function, through the [persister] when there is one (W5-04). */
    suspend fun runQueryFn(context: QueryFunctionContext, query: Query<T>): T {
        val wrap = persister ?: return queryFn(context)
        return wrap(queryFn, context, query)
    }

    /** W3-14: `error` changes always notify when `throwOnError` is set (a value or a function). */
    val throwOnErrorSet: Boolean get() = throwOnError || throwOnErrorFn != null

    /** True unless `enabled` (or its function) says no; a [skipToken] query is never enabled (W2-02, W2-03). */
    fun isEnabled(query: Query<T>): Boolean = enabledFn?.invoke(query) ?: enabled

    /** The stale time for [query], functions evaluated (W2-01). */
    fun staleTimeFor(query: Query<T>): StaleTime = staleTime.resolve(query)

    /** The poll interval for [query], or null for none (W2-02). */
    fun refetchIntervalFor(query: Query<T>): Duration? = if (refetchIntervalFn != null) refetchIntervalFn(query) else refetchInterval

    /** The initial data, calling its function (W2-02). */
    fun initialDataValue(): T? = if (initialDataFn != null) initialDataFn() else initialData

    /** When the initial data was fetched, calling its function (W2-02). */
    fun initialDataUpdatedAtValue(): Long? = if (initialDataUpdatedAtFn != null) initialDataUpdatedAtFn() else initialDataUpdatedAt

    /** W2-05. */
    fun shouldThrow(error: Throwable, query: Query<T>): Boolean = throwOnErrorFn?.invoke(error, query) ?: throwOnError

    /** False when `structuralSharing = false`; then select results keep their new instance too. */
    val sharesStructure: Boolean get() = structuralSharing

    /** W2-13: the data to store when [newData] replaces [oldData]. */
    fun share(oldData: T?, newData: T): T = when {
        structuralSharingFn != null -> structuralSharingFn(oldData, newData)
        structuralSharing -> replaceEqualDeep(oldData, newData)
        else -> newData
    }

    companion object {
        val DEFAULT_GC_TIME: Duration = 5.minutes

        @Suppress("UNCHECKED_CAST")
        fun <T : Any> from(options: QueryOptions<T>, defaults: QueryDefaults, imperative: Boolean = false): ResolvedQueryOptions<T> {
            val merged = defaults.mergedWith(options.asDefaults())
            val key = options.queryKey
            val given = merged.queryFn as (suspend (QueryFunctionContext) -> T)?
            val skip = isSkipToken(given)
            val fn: suspend (QueryFunctionContext) -> T = given ?: { throw MissingQueryFunctionException(key) }
            val hashFn = merged.queryKeyHashFn ?: ::hashQueryKey
            return ResolvedQueryOptions(
                queryKey = key,
                queryHash = options.queryHash ?: hashFn(key),
                queryFn = fn,
                hasQueryFn = given != null && !skip,
                staleTime = merged.staleTime ?: StaleTime.Zero,
                gcTime = merged.gcTime ?: DEFAULT_GC_TIME,
                // W2-03: skipToken disables the query.
                enabled = !skip && (merged.enabled ?: true),
                enabledFn = if (skip) null else merged.enabledFn as ((Query<T>) -> Boolean)?,
                // D13: fetchQuery/prefetchQuery/ensureQueryData do not retry unless told to.
                retry = merged.retry ?: if (imperative) RetryPolicy.Never else RetryPolicy.times(3),
                retryDelay = merged.retryDelay ?: RetryDelay.Exponential,
                retryOnMount = merged.retryOnMount ?: true,
                refetchOnMount = merged.refetchOnMount ?: RefetchMode.IfStale,
                refetchOnFocus = merged.refetchOnFocus ?: RefetchMode.IfStale,
                refetchOnReconnect = merged.refetchOnReconnect ?: RefetchMode.IfStale,
                refetchInterval = merged.refetchInterval,
                refetchIntervalFn = merged.refetchIntervalFn as ((Query<T>) -> Duration?)?,
                refetchIntervalInBackground = merged.refetchIntervalInBackground ?: false,
                // W5-04: a persister makes offlineFirst the default, so stored data is read even offline.
                networkMode = merged.networkMode ?: if (merged.persister != null) NetworkMode.OfflineFirst else NetworkMode.Online,
                cancelOnUnsubscribe = merged.cancelOnUnsubscribe ?: false,
                initialData = options.initialData,
                initialDataFn = options.initialDataFn,
                initialDataUpdatedAt = options.initialDataUpdatedAt,
                initialDataUpdatedAtFn = options.initialDataUpdatedAtFn,
                placeholderData = options.placeholderData,
                throwOnError = merged.throwOnError ?: false,
                throwOnErrorFn = merged.throwOnErrorFn as ((Throwable, Query<T>) -> Boolean)?,
                structuralSharing = merged.structuralSharing ?: true,
                structuralSharingFn = merged.structuralSharingFn as ((T?, T) -> T)?,
                meta = merged.meta,
                notifyOnChangeProps = merged.notifyOnChangeProps ?: NotifyOnChangeProps.All,
                persister = merged.persister as QueryPersister<T>?,
                isInfinite = given is InfinitePagesFn<*>,
            )
        }
    }
}

/** The query has no `queryFn`, neither in its options nor in matching defaults (D09). It becomes the query error. */
public class MissingQueryFunctionException(
    /** Key of the query without a function. */
    public val queryKey: QueryKey,
) : IllegalStateException("Missing queryFn for key $queryKey: pass one or use setQueryDefaults")

/**
 * SPEC B08 with W2-01: no data is always stale; [StaleTime.Static] data is never stale; otherwise invalidated data
 * is stale, and data older than the duration. [staleTime] must already be resolved.
 */
internal fun isStaleByTime(state: QueryState<*>, staleTime: StaleTime, now: Long): Boolean {
    if (state.data == null) return true
    if (staleTime is StaleTime.Static) return false
    if (state.isInvalidated) return true
    val duration = (staleTime as? StaleTime.Fixed)?.duration ?: Duration.ZERO
    if (duration.isInfinite()) return false
    return now - state.dataUpdatedAt >= duration.inWholeMilliseconds
}
