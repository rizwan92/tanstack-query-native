package querynative

import kotlin.math.min
import kotlin.math.pow
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

/** When a trigger (mount, focus, reconnect) refetches: only stale data, always, or never. */
public enum class RefetchMode {
    /** Refetch when the data is stale (the default; TanStack `true`). */
    IfStale,

    /** Always refetch (TanStack `"always"`). */
    Always,

    /** Never refetch (TanStack `false`). */
    Never,
}

/** How fetches react to the network state. */
public enum class NetworkMode {
    /** Offline fetches pause (`FetchStatus.Paused`) and continue on reconnect. */
    Online,

    /** Ignore the network state. */
    Always,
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

        /** The same delay every time. */
        public fun fixed(delay: Duration): RetryDelay = RetryDelay { _, _ -> delay }
    }
}

/** What a query function receives: its key and, for infinite queries, the page direction. */
public class QueryFunctionContext internal constructor(
    /** Key of the query being fetched. */
    public val queryKey: QueryKey,
    /** Direction for infinite-query page fetches; null for normal queries. */
    public val direction: FetchDirection?,
    internal val previousData: Any?,
    /** Shared by every attempt of one fetch, so a retry can continue where the last attempt stopped. */
    internal val fetchScratch: FetchScratch = FetchScratch(),
)

/** Per-fetch memory shared by the attempts of one fetch (used by infinite refetches). */
internal class FetchScratch {
    @Volatile
    var value: Any? = null
}

/**
 * Query options without a data type; used for client defaults and [QueryClient.setQueryDefaults].
 * Null fields are unset and fall through to the next level.
 */
public data class QueryDefaults(
    /** Default query function for matching keys. */
    val queryFn: (suspend (QueryFunctionContext) -> Any)? = null,
    /** Data younger than this is fresh. */
    val staleTime: Duration? = null,
    /** How long an inactive query stays cached. */
    val gcTime: Duration? = null,
    /** False: never fetch automatically. */
    val enabled: Boolean? = null,
    /** Retry policy. */
    val retry: RetryPolicy? = null,
    /** Delay between retries. */
    val retryDelay: RetryDelay? = null,
    /** Refetch rule when an observer subscribes. */
    val refetchOnMount: RefetchMode? = null,
    /** Refetch rule when the app is focused. */
    val refetchOnFocus: RefetchMode? = null,
    /** Refetch rule when the network comes back. */
    val refetchOnReconnect: RefetchMode? = null,
    /** Poll interval while observed. */
    val refetchInterval: Duration? = null,
    /** Network mode. */
    val networkMode: NetworkMode? = null,
    /** Cancel the running fetch when the last observer leaves (D20). */
    val cancelOnUnsubscribe: Boolean? = null,
) {
    /** These defaults overridden by every non-null field of [other]. */
    public fun mergedWith(other: QueryDefaults): QueryDefaults = QueryDefaults(
        queryFn = other.queryFn ?: queryFn,
        staleTime = other.staleTime ?: staleTime,
        gcTime = other.gcTime ?: gcTime,
        enabled = other.enabled ?: enabled,
        retry = other.retry ?: retry,
        retryDelay = other.retryDelay ?: retryDelay,
        refetchOnMount = other.refetchOnMount ?: refetchOnMount,
        refetchOnFocus = other.refetchOnFocus ?: refetchOnFocus,
        refetchOnReconnect = other.refetchOnReconnect ?: refetchOnReconnect,
        refetchInterval = other.refetchInterval ?: refetchInterval,
        networkMode = other.networkMode ?: networkMode,
        cancelOnUnsubscribe = other.cancelOnUnsubscribe ?: cancelOnUnsubscribe,
    )
}

/** Client-wide defaults for queries and mutations. */
public data class DefaultOptions(
    /** Defaults for every query. */
    val queries: QueryDefaults = QueryDefaults(),
    /** Defaults for every mutation. */
    val mutations: MutationDefaults = MutationDefaults(),
)

/**
 * Options for one query. Null fields use the defaults (SPEC §4). The query function can be passed as a
 * trailing lambda: `QueryOptions(queryKeyOf("todos"), staleTime = 1.minutes) { api.todos() }`.
 */
public data class QueryOptions<T : Any>(
    /** The key. */
    val queryKey: QueryKey,
    /** Data younger than this is fresh; `Duration.INFINITE` = never stale by time. Default 0. */
    val staleTime: Duration? = null,
    /** How long an inactive query stays cached; `Duration.INFINITE` = forever. Default 5 min. */
    val gcTime: Duration? = null,
    /** False: never fetch automatically; `refetch()` still works. Default true. */
    val enabled: Boolean? = null,
    /** Retry policy. Default 3 retries. */
    val retry: RetryPolicy? = null,
    /** Delay between retries. Default [RetryDelay.Exponential]. */
    val retryDelay: RetryDelay? = null,
    /** Refetch rule on subscribe. Default [RefetchMode.IfStale]. */
    val refetchOnMount: RefetchMode? = null,
    /** Refetch rule on focus. Default [RefetchMode.IfStale]. */
    val refetchOnFocus: RefetchMode? = null,
    /** Refetch rule on reconnect. Default [RefetchMode.IfStale]. */
    val refetchOnReconnect: RefetchMode? = null,
    /** Poll interval while the query has observers. Default off. */
    val refetchInterval: Duration? = null,
    /** Network mode. Default [NetworkMode.Online]. */
    val networkMode: NetworkMode? = null,
    /**
     * Default false: when the last observer leaves, the running attempt finishes but no retry starts (D20).
     * True: the running fetch is cancelled and the query reverts (B16).
     */
    val cancelOnUnsubscribe: Boolean? = null,
    /** Written to the cache as real data when the query has none. */
    val initialData: T? = null,
    /** Clock time (ms) [initialData] was fetched; default: now. */
    val initialDataUpdatedAt: Long? = null,
    /** Shown while pending, never cached; receives this observer's previous data. */
    val placeholderData: ((previousData: T?) -> T?)? = null,
    /** Fetches the data; may come from [QueryClient.setQueryDefaults] instead. */
    val queryFn: (suspend (QueryFunctionContext) -> T)? = null,
) {
    internal fun asDefaults(): QueryDefaults = QueryDefaults(
        queryFn = queryFn,
        staleTime = staleTime,
        gcTime = gcTime,
        enabled = enabled,
        retry = retry,
        retryDelay = retryDelay,
        refetchOnMount = refetchOnMount,
        refetchOnFocus = refetchOnFocus,
        refetchOnReconnect = refetchOnReconnect,
        refetchInterval = refetchInterval,
        networkMode = networkMode,
        cancelOnUnsubscribe = cancelOnUnsubscribe,
    )
}

/** Options after merging defaults: every value is set. */
internal class ResolvedQueryOptions<T : Any>(
    val queryKey: QueryKey,
    val queryFn: suspend (QueryFunctionContext) -> T,
    val hasQueryFn: Boolean,
    val staleTime: Duration,
    val gcTime: Duration,
    val enabled: Boolean,
    val retry: RetryPolicy,
    val retryDelay: RetryDelay,
    val refetchOnMount: RefetchMode,
    val refetchOnFocus: RefetchMode,
    val refetchOnReconnect: RefetchMode,
    val refetchInterval: Duration?,
    val networkMode: NetworkMode,
    val cancelOnUnsubscribe: Boolean,
    val initialData: T?,
    val initialDataUpdatedAt: Long?,
    val placeholderData: ((T?) -> T?)?,
) {
    companion object {
        val DEFAULT_GC_TIME: Duration = 5.minutes

        @Suppress("UNCHECKED_CAST")
        fun <T : Any> from(options: QueryOptions<T>, defaults: QueryDefaults, imperative: Boolean = false): ResolvedQueryOptions<T> {
            val merged = defaults.mergedWith(options.asDefaults())
            val key = options.queryKey
            val given = merged.queryFn as (suspend (QueryFunctionContext) -> T)?
            val fn: suspend (QueryFunctionContext) -> T = given ?: { throw MissingQueryFunctionException(key) }
            return ResolvedQueryOptions(
                queryKey = key,
                queryFn = fn,
                hasQueryFn = given != null,
                staleTime = merged.staleTime ?: Duration.ZERO,
                gcTime = merged.gcTime ?: DEFAULT_GC_TIME,
                enabled = merged.enabled ?: true,
                // D13: fetchQuery/prefetchQuery/ensureQueryData do not retry unless told to.
                retry = merged.retry ?: if (imperative) RetryPolicy.Never else RetryPolicy.times(3),
                retryDelay = merged.retryDelay ?: RetryDelay.Exponential,
                refetchOnMount = merged.refetchOnMount ?: RefetchMode.IfStale,
                refetchOnFocus = merged.refetchOnFocus ?: RefetchMode.IfStale,
                refetchOnReconnect = merged.refetchOnReconnect ?: RefetchMode.IfStale,
                refetchInterval = merged.refetchInterval,
                networkMode = merged.networkMode ?: NetworkMode.Online,
                cancelOnUnsubscribe = merged.cancelOnUnsubscribe ?: false,
                initialData = options.initialData,
                initialDataUpdatedAt = options.initialDataUpdatedAt,
                placeholderData = options.placeholderData,
            )
        }
    }
}

/** The query has no `queryFn`, neither in its options nor in matching defaults (D09). It becomes the query error. */
public class MissingQueryFunctionException(
    /** Key of the query without a function. */
    public val queryKey: QueryKey,
) : IllegalStateException("No queryFn for key $queryKey: pass one or use setQueryDefaults")

/** True when [state]'s data is stale for [staleTime] at [now] (SPEC B08). */
internal fun isStaleByTime(state: QueryState<*>, staleTime: Duration, now: Long): Boolean {
    if (state.data == null || state.isInvalidated) return true
    if (staleTime.isInfinite()) return false
    return now - state.dataUpdatedAt >= staleTime.inWholeMilliseconds
}
