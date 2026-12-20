package querynative

/** Whether a query has data: `Pending` (none yet), `Success`, `Error`. */
public enum class QueryStatus {
    /** No data yet. */
    Pending,

    /** Last fetch or write succeeded. */
    Success,

    /** Last fetch failed. */
    Error,
}

/** Whether a query function is running: `Fetching`, `Paused` (wants to fetch but offline), `Idle`. */
public enum class FetchStatus {
    /** The query function is running. */
    Fetching,

    /** A fetch waits for the network. */
    Paused,

    /** Nothing running. */
    Idle,
}

/** The state stored per query in the cache (SPEC §3). */
public data class QueryState<out T>(
    /** Last successful data; kept when a later fetch fails. */
    val data: T? = null,
    /** Clock time (ms) of the last data write; 0 if none. */
    val dataUpdatedAt: Long = 0,
    /** Number of data writes (fetches and `setQueryData`). */
    val dataUpdateCount: Int = 0,
    /** Last error; cleared by a successful fetch or a data write. */
    val error: Throwable? = null,
    /** Clock time (ms) of the last error; 0 if none. */
    val errorUpdatedAt: Long = 0,
    /** Number of fetches that ended in an error. */
    val errorUpdateCount: Int = 0,
    /** Failed attempts in the current fetch. */
    val failureCount: Int = 0,
    /** Error of the last failed attempt in the current fetch. */
    val failureReason: Throwable? = null,
    /** Pending, success or error. */
    val status: QueryStatus = QueryStatus.Pending,
    /** Fetching, paused or idle. */
    val fetchStatus: FetchStatus = FetchStatus.Idle,
    /** Set by `invalidateQueries`; cleared by a successful fetch or a data write. */
    val isInvalidated: Boolean = false,
    /** Direction of the current or last infinite-query fetch; null for full fetches. */
    val fetchDirection: FetchDirection? = null,
)

/** What an observer sees: the query state after `select`/placeholder, plus derived flags (SPEC §3). */
public data class QueryResult<out T>(
    /** Data after `select`, or placeholder data. */
    val data: T?,
    /** Last error. */
    val error: Throwable?,
    /** Pending, success or error (success while placeholder data is shown). */
    val status: QueryStatus,
    /** Fetching, paused or idle. */
    val fetchStatus: FetchStatus,
    /** Clock time (ms) of the last data write. */
    val dataUpdatedAt: Long,
    /** Clock time (ms) of the last error. */
    val errorUpdatedAt: Long,
    /** Failed attempts in the current fetch. */
    val failureCount: Int,
    /** Error of the last failed attempt. */
    val failureReason: Throwable?,
    /** True while [data] is placeholder data. */
    val isPlaceholderData: Boolean,
    /** True when the data is stale for this observer's `staleTime`. */
    val isStale: Boolean,
    /** True once at least one fetch finished (or data was written). */
    val isFetched: Boolean,
    /** True once a fetch finished (or data was written) after this observer attached to the query (W2-11). */
    val isFetchedAfterMount: Boolean = false,
    /** The resolved `enabled` option of this observer (W2-11). */
    val isEnabled: Boolean = true,
) {
    internal var owner: QueryObserver<*, *>? = null

    /**
     * Change detection (D02): every field except [dataUpdatedAt] and [errorUpdatedAt]. A new error is a different
     * [error], so ignoring its timestamp loses nothing.
     */
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is QueryResult<*>) return false
        return data == other.data &&
            error == other.error &&
            status == other.status &&
            fetchStatus == other.fetchStatus &&
            failureCount == other.failureCount &&
            failureReason == other.failureReason &&
            isPlaceholderData == other.isPlaceholderData &&
            isStale == other.isStale &&
            isFetched == other.isFetched &&
            isFetchedAfterMount == other.isFetchedAfterMount &&
            isEnabled == other.isEnabled
    }

    override fun hashCode(): Int {
        var h = data?.hashCode() ?: 0
        h = 31 * h + (error?.hashCode() ?: 0)
        h = 31 * h + status.hashCode()
        h = 31 * h + fetchStatus.hashCode()
        h = 31 * h + failureCount
        h = 31 * h + (failureReason?.hashCode() ?: 0)
        h = 31 * h + isPlaceholderData.hashCode()
        h = 31 * h + isStale.hashCode()
        h = 31 * h + isFetched.hashCode()
        h = 31 * h + isFetchedAfterMount.hashCode()
        h = 31 * h + isEnabled.hashCode()
        return h
    }

    /** No data yet. */
    val isPending: Boolean get() = status == QueryStatus.Pending

    /** Has data. */
    val isSuccess: Boolean get() = status == QueryStatus.Success

    /** Last fetch failed. */
    val isError: Boolean get() = status == QueryStatus.Error

    /** A fetch is running. */
    val isFetching: Boolean get() = fetchStatus == FetchStatus.Fetching

    /** A fetch waits for the network. */
    val isPaused: Boolean get() = fetchStatus == FetchStatus.Paused

    /** First load in progress: pending and fetching. */
    val isLoading: Boolean get() = isPending && isFetching

    /** Background refetch: fetching with data (or an error) already there. */
    val isRefetching: Boolean get() = isFetching && !isPending

    /** Refetches now (cancels a running fetch); fire and forget. */
    public fun refetch() {
        owner?.refetch()
    }

    /**
     * Refetches and suspends until done; returns the new result. Errors are in the result; with [throwOnError] the
     * fetch error is thrown (W2-05).
     */
    @Suppress("UNCHECKED_CAST")
    public suspend fun refetchAsync(throwOnError: Boolean = false): QueryResult<T> =
        (owner?.refetchAsync(throwOnError) as QueryResult<T>?) ?: this
}
