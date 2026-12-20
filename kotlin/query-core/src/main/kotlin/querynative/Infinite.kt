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

/** What an infinite query function receives: the [QueryFunctionContext] (client, key, meta) plus page param and direction. */
public class PageContext<out TParam> internal constructor(
    base: QueryFunctionContext,
    /** Param of the page to load. */
    public val pageParam: TParam,
    /** Forward (next page or refetch) or backward (previous page). */
    override val direction: FetchDirection,
) : QueryFunctionContext(base.client, base.queryKey, base.meta, direction, base.previousData, base.fetchScratch)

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
    /** Keep at most this many pages; null or 0 = no limit (D19). */
    val maxPages: Int? = null,
    /** See [QueryOptions.staleTime]. */
    val staleTime: StaleTime? = null,
    /** See [QueryOptions.gcTime]. */
    val gcTime: Duration? = null,
    /** See [QueryOptions.enabled]. */
    val enabled: Boolean? = null,
    /** See [QueryOptions.enabledFn]. */
    val enabledFn: ((Query<InfiniteData<TPage, TParam>>) -> Boolean)? = null,
    /** See [QueryOptions.retry]. */
    val retry: RetryPolicy? = null,
    /** See [QueryOptions.retryDelay]. */
    val retryDelay: RetryDelay? = null,
    /** See [QueryOptions.retryOnMount]. */
    val retryOnMount: Boolean? = null,
    /** See [QueryOptions.refetchOnMount]. */
    val refetchOnMount: RefetchMode? = null,
    /** See [QueryOptions.refetchOnFocus]. */
    val refetchOnFocus: RefetchMode? = null,
    /** See [QueryOptions.refetchOnReconnect]. */
    val refetchOnReconnect: RefetchMode? = null,
    /** See [QueryOptions.refetchInterval]. */
    val refetchInterval: Duration? = null,
    /** See [QueryOptions.refetchIntervalFn]. */
    val refetchIntervalFn: ((Query<InfiniteData<TPage, TParam>>) -> Duration?)? = null,
    /** See [QueryOptions.refetchIntervalInBackground]. */
    val refetchIntervalInBackground: Boolean? = null,
    /** See [QueryOptions.networkMode]. */
    val networkMode: NetworkMode? = null,
    /** See [QueryOptions.cancelOnUnsubscribe]. */
    val cancelOnUnsubscribe: Boolean? = null,
    /** See [QueryOptions.throwOnError]. */
    val throwOnError: Boolean? = null,
    /** See [QueryOptions.throwOnErrorFn]. */
    val throwOnErrorFn: ((error: Throwable, query: Query<InfiniteData<TPage, TParam>>) -> Boolean)? = null,
    /** See [QueryOptions.structuralSharing]. */
    val structuralSharing: Boolean? = null,
    /** See [QueryOptions.structuralSharingFn]. */
    val structuralSharingFn: ((oldData: InfiniteData<TPage, TParam>?, newData: InfiniteData<TPage, TParam>) -> InfiniteData<TPage, TParam>)? = null,
    /** See [QueryOptions.queryKeyHashFn]. */
    val queryKeyHashFn: ((QueryKey) -> String)? = null,
    /** See [QueryOptions.meta]; also in the [PageContext]. */
    val meta: QueryMeta? = null,
    /** See [QueryOptions.notifyOnChangeProps]. */
    val notifyOnChangeProps: NotifyOnChangeProps? = null,
    /** See [QueryOptions.persister]; it wraps the whole page fetch, so it runs once per fetch (W5-04). */
    val persister: QueryPersister<InfiniteData<TPage, TParam>>? = null,
    /**
     * How many pages a full fetch loads (W3-10, TanStack `pages`): with no data it loads up to this many pages with
     * `getNextPageParam`, stopping early when that returns null. Null = one page, or as many as are loaded on refetch.
     */
    val pages: Int? = null,
    /** Fetches one page; [skipToken] disables the query (W2-03). */
    val queryFn: suspend (PageContext<TParam>) -> TPage,
) {
    init {
        requireNonNegative(gcTime, "gcTime")
        requireNonNegative(refetchInterval, "refetchInterval")
    }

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
        enabledFn = enabledFn,
        retry = retry,
        retryDelay = retryDelay,
        retryOnMount = retryOnMount,
        refetchOnMount = refetchOnMount,
        refetchOnFocus = refetchOnFocus,
        refetchOnReconnect = refetchOnReconnect,
        refetchInterval = refetchInterval,
        refetchIntervalFn = refetchIntervalFn,
        refetchIntervalInBackground = refetchIntervalInBackground,
        networkMode = networkMode,
        cancelOnUnsubscribe = cancelOnUnsubscribe,
        throwOnError = throwOnError,
        throwOnErrorFn = throwOnErrorFn,
        structuralSharing = structuralSharing,
        structuralSharingFn = structuralSharingFn,
        queryKeyHashFn = queryKeyHashFn,
        meta = meta,
        notifyOnChangeProps = notifyOnChangeProps,
        persister = persister,
        queryFn = if (isSkipToken(queryFn)) skipToken else InfinitePagesFn(::fetchPages),
    )

    private suspend fun fetchPages(ctx: QueryFunctionContext): InfiniteData<TPage, TParam> {
        @Suppress("UNCHECKED_CAST")
        val old = ctx.previousData as InfiniteData<TPage, TParam>?
        suspend fun page(param: TParam, direction: FetchDirection) = queryFn(PageContext(ctx, param, direction))

        if (old == null || old.pages.isEmpty()) {
            if (ctx.direction == null || pages != null) return refetchPages(ctx, old, ::page)
            return InfiniteData(listOf(page(initialPageParam, FetchDirection.Forward)), listOf(initialPageParam))
        }
        when (ctx.direction) {
            FetchDirection.Forward -> {
                val param = nextParam(old) ?: return old
                val newPage = page(param, FetchDirection.Forward)
                return InfiniteData(old.pages.addBounded(newPage, maxPages), old.pageParams.addBounded(param, maxPages))
            }
            FetchDirection.Backward -> {
                val param = previousParam(old) ?: return old
                val newPage = page(param, FetchDirection.Backward)
                return InfiniteData(
                    old.pages.addBounded(newPage, maxPages, prepend = true),
                    old.pageParams.addBounded(param, maxPages, prepend = true),
                )
            }
            null -> return refetchPages(ctx, old, ::page)
        }
    }

    /**
     * Fetches pages in order from the first param, recomputing each next param from the fresh pages (B35): as many
     * pages as are loaded, or [pages] (W3-10); stops early when a next param is null. Pages already fetched by an
     * earlier attempt of this fetch are kept, so a retry continues at the failed page.
     */
    private suspend fun refetchPages(
        ctx: QueryFunctionContext,
        old: InfiniteData<TPage, TParam>?,
        page: suspend (TParam, FetchDirection) -> TPage,
    ): InfiniteData<TPage, TParam> {
        val oldParams = old?.pageParams.orEmpty()
        val target = pages?.takeIf { it > 0 } ?: (old?.pages?.size ?: 0).coerceAtLeast(1)
        @Suppress("UNCHECKED_CAST")
        val progress = ctx.fetchScratch.value as? RefetchProgress<TPage, TParam>
            ?: RefetchProgress<TPage, TParam>().also { ctx.fetchScratch.value = it }
        val fetched = progress.pages
        val params = progress.params
        while (fetched.size < target) {
            val param = if (fetched.isEmpty()) {
                if (oldParams.isNotEmpty()) oldParams.first() else initialPageParam
            } else {
                getNextPageParam(fetched.last(), fetched.toList(), params.last(), params.toList()) ?: break
            }
            fetched += page(param, FetchDirection.Forward)
            params += param
        }
        return InfiniteData(fetched.toList(), params.toList())
    }
}

/** The query function of an infinite query: marks the query as infinite (W5-02) and loads its pages. */
internal data class InfinitePagesFn<T>(
    private val fetch: suspend (QueryFunctionContext) -> T,
) : suspend (QueryFunctionContext) -> T {
    override suspend fun invoke(p1: QueryFunctionContext): T = fetch(p1)
}

private class RefetchProgress<TPage, TParam> {
    val pages = mutableListOf<TPage>()
    val params = mutableListOf<TParam>()
}

/** [item] appended (or prepended), keeping at most [max] items from the far end; null or 0 = no limit (B36, D19). */
internal fun <T> List<T>.addBounded(item: T, max: Int?, prepend: Boolean = false): List<T> {
    val all = if (prepend) listOf(item) + this else this + item
    if (max == null || max <= 0 || all.size <= max) return all
    return if (prepend) all.take(max) else all.takeLast(max)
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

    /** Loads the next page (the first page when none is loaded, D29); ignored while a fetch runs (B37, D12). */
    public fun fetchNextPage() {
        owner?.fetchNextPage()
    }

    /** Loads the previous page (the first page when none is loaded); ignored while a fetch runs. */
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
    private val client: QueryClient,
    options: InfiniteQueryOptions<TPage, TParam>,
) {
    @Volatile
    private var currentOptions: InfiniteQueryOptions<TPage, TParam> = options
    private val base = QueryObserver(client, options.toQueryOptions())
    private val mutableResult = MutableStateFlow(compute(base.result.value, base.currentQuery.state.value, options))

    /** The latest delivered result (filtered by `notifyOnChangeProps`, W3-14). */
    public val result: StateFlow<InfiniteQueryResult<TPage, TParam>> = mutableResult.asStateFlow()

    /** The options given last. */
    public val options: InfiniteQueryOptions<TPage, TParam> get() = currentOptions

    init {
        base.onPublish = { mutableResult.value = compute(base.result.value, base.currentQuery.state.value, currentOptions) }
    }

    /** The latest result, whether or not it was delivered (W3-13). */
    public fun getCurrentResult(): InfiniteQueryResult<TPage, TParam> =
        compute(base.getCurrentResult(), base.currentQuery.state.value, currentOptions)

    /** Starts observing. */
    public fun subscribe(): Unit = base.subscribe()

    /** Stops observing. */
    public fun unsubscribe(): Unit = base.unsubscribe()

    /** Changes options; a new key moves to that query. */
    public fun setOptions(options: InfiniteQueryOptions<TPage, TParam>) {
        currentOptions = options
        base.setOptions(options.toQueryOptions())
    }

    /** The result for [options] without subscribing, as a first frame would show it (W3-13). */
    public fun getOptimisticResult(options: InfiniteQueryOptions<TPage, TParam>): InfiniteQueryResult<TPage, TParam> {
        val queryOptions = options.toQueryOptions()
        val r = base.getOptimisticResult(queryOptions)
        val q = client.queryCache.build(queryOptions)
        return compute(r, q.state.value, options)
    }

    /** Fetches with [options] (paging included) and returns the result (W3-13); see [QueryObserver.fetchOptimistic]. */
    public suspend fun fetchOptimistic(options: InfiniteQueryOptions<TPage, TParam>): InfiniteQueryResult<TPage, TParam> {
        val queryOptions = options.toQueryOptions()
        val r = base.fetchOptimistic(queryOptions)
        val q = client.queryCache.build(queryOptions)
        return compute(r, q.state.value, options)
    }

    /** Loads the next page (the first page when none is loaded, D29); ignored while a fetch runs (B37, D12). */
    public fun fetchNextPage() {
        fetchPage(FetchDirection.Forward)
    }

    /** Loads the next page and waits for it. */
    public suspend fun fetchNextPageAsync(): InfiniteQueryResult<TPage, TParam> {
        fetchPage(FetchDirection.Forward)?.join()
        base.refresh()
        return getCurrentResult()
    }

    /** Loads the previous page (the first page when none is loaded); ignored while a fetch runs. */
    public fun fetchPreviousPage() {
        fetchPage(FetchDirection.Backward)
    }

    /** Loads the previous page and waits for it. */
    public suspend fun fetchPreviousPageAsync(): InfiniteQueryResult<TPage, TParam> {
        fetchPage(FetchDirection.Backward)?.join()
        base.refresh()
        return getCurrentResult()
    }

    private fun fetchPage(direction: FetchDirection): Deferred<*>? {
        val query = base.currentQuery
        if (query.isFetchRunning) return null
        return base.fetch(direction, cancelRefetch = false)
    }

    /** Refetches every loaded page. */
    public fun refetch(): Unit = base.refetch()

    private fun compute(
        r: QueryResult<InfiniteData<TPage, TParam>>,
        s: QueryState<InfiniteData<TPage, TParam>>,
        opts: InfiniteQueryOptions<TPage, TParam>,
    ): InfiniteQueryResult<TPage, TParam> {
        val data = r.data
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
