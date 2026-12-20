package querynative

import kotlinx.coroutines.Deferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.time.Duration

/** The cached data of an infinite query: loaded pages and the params that loaded them, in order. */
public data class InfiniteData<out TPage, out TParam>(
    /** Loaded pages, first to last. */
    val pages: List<TPage>,
    /** The param of each page. */
    val pageParams: List<TParam>,
)

/** What an infinite query function receives: key, page param and direction. */
public class PageContext<out TParam> internal constructor(
    /** Key of the query. */
    public val queryKey: QueryKey,
    /** Param of the page to load. */
    public val pageParam: TParam,
    /** Forward (next page or refetch) or backward (previous page). */
    public val direction: FetchDirection,
)

/** Options for an infinite (paged) query (SPEC §6). Shared fields mean the same as in [QueryOptions]. */
public data class InfiniteQueryOptions<TPage : Any, TParam>(
    /** The key. */
    val queryKey: QueryKey,
    /** Param of the first page. */
    val initialPageParam: TParam,
    /** Param of the page after the last one, or null when there is none. */
    val getNextPageParam: (lastPage: TPage, allPages: List<TPage>, lastPageParam: TParam, allPageParams: List<TParam>) -> TParam?,
    /** Param of the page before the first one, or null when there is none. */
    val getPreviousPageParam: ((firstPage: TPage, allPages: List<TPage>, firstPageParam: TParam, allPageParams: List<TParam>) -> TParam?)? = null,
    /** Keep at most this many pages. */
    val maxPages: Int? = null,
    /** See [QueryOptions.staleTime]. */
    val staleTime: Duration? = null,
    /** See [QueryOptions.gcTime]. */
    val gcTime: Duration? = null,
    /** See [QueryOptions.enabled]. */
    val enabled: Boolean? = null,
    /** See [QueryOptions.retry]. */
    val retry: RetryPolicy? = null,
    /** See [QueryOptions.retryDelay]. */
    val retryDelay: RetryDelay? = null,
    /** See [QueryOptions.refetchOnMount]. */
    val refetchOnMount: RefetchMode? = null,
    /** See [QueryOptions.refetchOnFocus]. */
    val refetchOnFocus: RefetchMode? = null,
    /** See [QueryOptions.refetchOnReconnect]. */
    val refetchOnReconnect: RefetchMode? = null,
    /** See [QueryOptions.refetchInterval]. */
    val refetchInterval: Duration? = null,
    /** See [QueryOptions.networkMode]. */
    val networkMode: NetworkMode? = null,
    /** Fetches one page. */
    val queryFn: suspend (PageContext<TParam>) -> TPage,
) {
    internal fun nextParam(data: InfiniteData<TPage, TParam>): TParam? =
        if (data.pages.isEmpty()) null
        else getNextPageParam(data.pages.last(), data.pages, data.pageParams.last(), data.pageParams)

    internal fun previousParam(data: InfiniteData<TPage, TParam>): TParam? {
        val fn = getPreviousPageParam ?: return null
        return if (data.pages.isEmpty()) null else fn(data.pages.first(), data.pages, data.pageParams.first(), data.pageParams)
    }

    /** The equivalent plain query whose function implements paging (B33–B36). */
    internal fun toQueryOptions(): QueryOptions<InfiniteData<TPage, TParam>> = QueryOptions(
        queryKey = queryKey,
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
        queryFn = ::fetchPages,
    )

    private suspend fun fetchPages(ctx: QueryFunctionContext): InfiniteData<TPage, TParam> {
        @Suppress("UNCHECKED_CAST")
        val old = ctx.previousData as InfiniteData<TPage, TParam>?
        suspend fun page(param: TParam, direction: FetchDirection) = queryFn(PageContext(ctx.queryKey, param, direction))

        if (old == null || old.pages.isEmpty()) {
            return InfiniteData(listOf(page(initialPageParam, FetchDirection.Forward)), listOf(initialPageParam))
        }
        when (ctx.direction) {
            FetchDirection.Forward -> {
                val param = nextParam(old) ?: return old
                val pages = old.pages + page(param, FetchDirection.Forward)
                val params = old.pageParams + param
                val drop = maxPages?.let { (pages.size - it).coerceAtLeast(0) } ?: 0
                return InfiniteData(pages.drop(drop), params.drop(drop))
            }
            FetchDirection.Backward -> {
                val param = previousParam(old) ?: return old
                val pages = listOf(page(param, FetchDirection.Backward)) + old.pages
                val params = listOf(param) + old.pageParams
                val drop = maxPages?.let { (pages.size - it).coerceAtLeast(0) } ?: 0
                return InfiniteData(pages.dropLast(drop), params.dropLast(drop))
            }
            null -> {
                // Refetch every loaded page in order, recomputing params from the fresh pages (B35).
                val pages = mutableListOf<TPage>()
                val params = mutableListOf<TParam>()
                var param: TParam = old.pageParams.first()
                for (i in old.pages.indices) {
                    if (i > 0) param = getNextPageParam(pages.last(), pages.toList(), params.last(), params.toList()) ?: break
                    pages += page(param, FetchDirection.Forward)
                    params += param
                }
                return InfiniteData(pages, params)
            }
        }
    }
}

/** What an infinite-query observer sees (SPEC §6). The base result is in [query]. */
public data class InfiniteQueryResult<TPage : Any, TParam>(
    /** The plain query result over [InfiniteData]. */
    val query: QueryResult<InfiniteData<TPage, TParam>>,
    /** A next page exists. */
    val hasNextPage: Boolean,
    /** A previous page exists. */
    val hasPreviousPage: Boolean,
    /** The next page is loading. */
    val isFetchingNextPage: Boolean,
    /** The previous page is loading. */
    val isFetchingPreviousPage: Boolean,
    /** Loading the next page failed. */
    val isFetchNextPageError: Boolean,
    /** Loading the previous page failed. */
    val isFetchPreviousPageError: Boolean,
) {
    internal var owner: InfiniteQueryObserver<TPage, TParam>? = null

    /** Loaded pages and params. */
    val data: InfiniteData<TPage, TParam>? get() = query.data

    /** All loaded pages, or empty. */
    val pages: List<TPage> get() = query.data?.pages.orEmpty()

    /** Last error. */
    val error: Throwable? get() = query.error

    /** Pending, success or error. */
    val status: QueryStatus get() = query.status

    /** Fetching, paused or idle. */
    val fetchStatus: FetchStatus get() = query.fetchStatus

    /** No data yet. */
    val isPending: Boolean get() = query.isPending

    /** Has data. */
    val isSuccess: Boolean get() = query.isSuccess

    /** Last fetch failed. */
    val isError: Boolean get() = query.isError

    /** A fetch is running (any page). */
    val isFetching: Boolean get() = query.isFetching

    /** First load in progress. */
    val isLoading: Boolean get() = query.isLoading

    /** A full background refetch (not a page fetch) is running. */
    val isRefetching: Boolean get() = query.isRefetching && !isFetchingNextPage && !isFetchingPreviousPage

    /** Loads the next page; ignored while a fetch runs or before the first page exists (B37, D12). */
    public fun fetchNextPage() {
        owner?.fetchNextPage()
    }

    /** Loads the previous page; ignored while a fetch runs or before the first page exists. */
    public fun fetchPreviousPage() {
        owner?.fetchPreviousPage()
    }

    /** Refetches every loaded page (B35). */
    public fun refetch() {
        owner?.refetch()
    }
}

/** Watches one infinite query; see [QueryObserver] for subscribe semantics. */
public class InfiniteQueryObserver<TPage : Any, TParam>(
    client: QueryClient,
    options: InfiniteQueryOptions<TPage, TParam>,
) {
    @Volatile
    private var options: InfiniteQueryOptions<TPage, TParam> = options
    private val base = QueryObserver(client, options.toQueryOptions())
    private val mutableResult = MutableStateFlow(compute())

    /** The latest result. */
    public val result: StateFlow<InfiniteQueryResult<TPage, TParam>> = mutableResult.asStateFlow()

    init {
        base.onResultChange = { mutableResult.value = compute() }
    }

    /** Starts observing. */
    public fun subscribe(): Unit = base.subscribe()

    /** Stops observing. */
    public fun unsubscribe(): Unit = base.unsubscribe()

    /** Changes options; a new key moves to that query. */
    public fun setOptions(options: InfiniteQueryOptions<TPage, TParam>) {
        this.options = options
        base.setOptions(options.toQueryOptions())
    }

    /** Loads the next page; ignored while a fetch runs or before the first page exists (B37, D12). */
    public fun fetchNextPage() {
        fetchPage(FetchDirection.Forward)
    }

    /** Loads the next page and waits for it. */
    public suspend fun fetchNextPageAsync(): InfiniteQueryResult<TPage, TParam> {
        fetchPage(FetchDirection.Forward)?.join()
        return result.value
    }

    /** Loads the previous page; ignored while a fetch runs or before the first page exists. */
    public fun fetchPreviousPage() {
        fetchPage(FetchDirection.Backward)
    }

    /** Loads the previous page and waits for it. */
    public suspend fun fetchPreviousPageAsync(): InfiniteQueryResult<TPage, TParam> {
        fetchPage(FetchDirection.Backward)?.join()
        return result.value
    }

    private fun fetchPage(direction: FetchDirection): Deferred<*>? {
        val query = base.currentQuery
        if (query.isFetchRunning || query.state.value.data == null) return null
        return base.fetch(direction, cancelRefetch = false)
    }

    /** Refetches every loaded page. */
    public fun refetch(): Unit = base.refetch()

    private fun compute(): InfiniteQueryResult<TPage, TParam> {
        val r = base.result.value
        val s = base.currentQuery.state.value
        val data = r.data
        val opts = options
        val fetching = s.fetchStatus == FetchStatus.Fetching
        val isError = s.status == QueryStatus.Error
        return InfiniteQueryResult(
            query = r,
            hasNextPage = data != null && opts.nextParam(data) != null,
            hasPreviousPage = data != null && opts.previousParam(data) != null,
            isFetchingNextPage = fetching && s.fetchDirection == FetchDirection.Forward,
            isFetchingPreviousPage = fetching && s.fetchDirection == FetchDirection.Backward,
            isFetchNextPageError = isError && s.fetchDirection == FetchDirection.Forward,
            isFetchPreviousPageError = isError && s.fetchDirection == FetchDirection.Backward,
        ).also { it.owner = this }
    }
}
