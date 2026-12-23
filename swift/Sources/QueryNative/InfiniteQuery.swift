import Foundation
import Observation

/// The data of an infinite query: loaded pages and the params used to fetch them.
public struct InfiniteData<Page: Sendable, Param: Sendable>: Sendable {
    /// Loaded pages, in order.
    public var pages: [Page]
    /// The param of each page, same order.
    public var pageParams: [Param]

    /// Creates infinite data.
    public init(pages: [Page], pageParams: [Param]) {
        self.pages = pages
        self.pageParams = pageParams
    }
}

extension InfiniteData: Equatable where Page: Equatable, Param: Equatable {}
extension InfiniteData: Hashable where Page: Hashable, Param: Hashable {}

/// What an infinite query function receives.
public struct InfiniteQueryFunctionContext<Param: Sendable>: Sendable {
    /// The key of the query.
    public let queryKey: QueryKey
    /// The param of the page to fetch.
    public let pageParam: Param
    /// `forward` for first, next and refetched pages; `backward` for previous pages.
    public let direction: FetchDirection
    /// The client that runs the fetch.
    public let client: QueryClient
    /// The query's `meta` (W2-06).
    public let meta: QueryMeta?
}

/// Options for a paged ("load more") query.
public struct InfiniteQueryOptions<Page: Sendable, Param: Sendable>: Sendable {
    /// Computes the param after `lastPage`; `nil` = no next page. When `Param` is itself optional (a cursor `String?`),
    /// a nil cursor also means no next page, as TanStack's `null` does (B27).
    public typealias NextParam = @Sendable (_ lastPage: Page, _ allPages: [Page], _ lastPageParam: Param, _ allPageParams: [Param]) -> Param?
    /// Computes the param before `firstPage`; `nil` = no previous page (or a nil cursor, B27).
    public typealias PreviousParam = @Sendable (_ firstPage: Page, _ allPages: [Page], _ firstPageParam: Param, _ allPageParams: [Param]) -> Param?
    /// A value or a function of the query (W2-02).
    public typealias Option<Value: Sendable> = QueryOptionValue<Value, CachedQuery<InfiniteData<Page, Param>>>

    /// The key.
    public var queryKey: QueryKey
    /// Fetches one page. Runs off the main actor.
    public var queryFn: @Sendable (InfiniteQueryFunctionContext<Param>) async throws -> Page
    /// The param of the first page.
    public var initialPageParam: Param
    /// The next-page param.
    public var getNextPageParam: NextParam
    /// The previous-page param (optional).
    public var getPreviousPageParam: PreviousParam?
    /// Keep at most this many pages; fetching beyond drops pages from the other end. `nil` or 0 = no limit (D19).
    public var maxPages: Int?
    /// True when the query function is `.skip` (W2-03).
    public var isSkipped: Bool = false
    /// See `QueryOptions.enabled`.
    public var enabled: Option<Bool>?
    /// See `QueryOptions.staleTime`.
    public var staleTime: Option<StaleTime>?
    /// See `QueryOptions.gcTime`.
    public var gcTime: QueryDuration?
    /// See `QueryOptions.retry`.
    public var retry: RetryPolicy?
    /// See `QueryOptions.retryDelay`.
    public var retryDelay: RetryDelay?
    /// See `QueryOptions.refetchOnMount`.
    public var refetchOnMount: Option<RefetchTrigger>?
    /// See `QueryOptions.refetchOnFocus`.
    public var refetchOnFocus: Option<RefetchTrigger>?
    /// See `QueryOptions.refetchOnReconnect`.
    public var refetchOnReconnect: Option<RefetchTrigger>?
    /// See `QueryOptions.refetchInterval`.
    public var refetchInterval: Option<QueryDuration>?
    /// See `QueryOptions.networkMode`.
    public var networkMode: NetworkMode?
    /// See `QueryOptions.placeholderData`.
    public var placeholderData: PlaceholderData<InfiniteData<Page, Param>>?
    /// See `QueryOptions.cancelOnUnsubscribe`.
    public var cancelOnUnsubscribe: Bool?
    /// See `QueryOptions.refetchIntervalInBackground`.
    public var refetchIntervalInBackground: Bool?
    /// See `QueryOptions.retryOnMount`.
    public var retryOnMount: Bool?
    /// See `QueryOptions.meta`; also passed to `queryFn` (W2-06).
    public var meta: QueryMeta?
    /// See `QueryOptions.notifyOnChangeProps` (W3-14).
    public var notifyOnChangeProps: NotifyOnChangeProps?
    /// See `QueryOptions.persister` (W5-04): wraps the whole fetch (all pages of a refetch).
    public var persister: QueryPersister<InfiniteData<Page, Param>>?

    /// Creates infinite query options.
    public init(
        queryKey: QueryKey,
        initialPageParam: Param,
        getNextPageParam: @escaping NextParam,
        getPreviousPageParam: PreviousParam? = nil,
        maxPages: Int? = nil,
        enabled: Option<Bool>? = nil,
        staleTime: Option<StaleTime>? = nil,
        gcTime: QueryDuration? = nil,
        retry: RetryPolicy? = nil,
        retryDelay: RetryDelay? = nil,
        refetchOnMount: Option<RefetchTrigger>? = nil,
        refetchOnFocus: Option<RefetchTrigger>? = nil,
        refetchOnReconnect: Option<RefetchTrigger>? = nil,
        refetchInterval: Option<QueryDuration>? = nil,
        networkMode: NetworkMode? = nil,
        placeholderData: PlaceholderData<InfiniteData<Page, Param>>? = nil,
        cancelOnUnsubscribe: Bool? = nil,
        refetchIntervalInBackground: Bool? = nil,
        retryOnMount: Bool? = nil,
        meta: QueryMeta? = nil,
        notifyOnChangeProps: NotifyOnChangeProps? = nil,
        persister: QueryPersister<InfiniteData<Page, Param>>? = nil,
        queryFn: @escaping @Sendable (InfiniteQueryFunctionContext<Param>) async throws -> Page
    ) {
        self.queryKey = queryKey
        self.queryFn = queryFn
        self.initialPageParam = initialPageParam
        self.getNextPageParam = getNextPageParam
        self.getPreviousPageParam = getPreviousPageParam
        self.maxPages = maxPages
        self.enabled = enabled
        self.staleTime = staleTime
        self.gcTime = gcTime
        self.retry = retry
        self.retryDelay = retryDelay
        self.refetchOnMount = refetchOnMount
        self.refetchOnFocus = refetchOnFocus
        self.refetchOnReconnect = refetchOnReconnect
        self.refetchInterval = refetchInterval
        self.networkMode = networkMode
        self.placeholderData = placeholderData
        self.cancelOnUnsubscribe = cancelOnUnsubscribe
        self.refetchIntervalInBackground = refetchIntervalInBackground
        self.retryOnMount = retryOnMount
        self.meta = meta
        self.notifyOnChangeProps = notifyOnChangeProps
        self.persister = persister
    }

    /// Creates options whose query function is `.skip` (W2-03): only cached pages are shown.
    public init(
        queryKey: QueryKey,
        initialPageParam: Param,
        getNextPageParam: @escaping NextParam,
        getPreviousPageParam: PreviousParam? = nil,
        maxPages: Int? = nil,
        enabled: Option<Bool>? = nil,
        staleTime: Option<StaleTime>? = nil,
        gcTime: QueryDuration? = nil,
        meta: QueryMeta? = nil,
        queryFn: SkipToken
    ) {
        self.init(
            queryKey: queryKey, initialPageParam: initialPageParam, getNextPageParam: getNextPageParam,
            getPreviousPageParam: getPreviousPageParam, maxPages: maxPages, enabled: enabled, staleTime: staleTime,
            gcTime: gcTime, meta: meta,
            queryFn: { context in throw QueryError.missingQueryFunction(context.queryKey) }
        )
        self.isSkipped = true
    }

    /// The equivalent plain query options (usable with `fetchQuery`, `prefetchQuery`, `getQueryData`).
    public var queryOptions: QueryOptions<InfiniteData<Page, Param>> { queryOptions(pages: nil) }

    /// The equivalent plain query options whose fetches load `pages` pages (W3-10): the first page and then
    /// next pages until there are `pages` or `getNextPageParam` returns nil. `nil` = as many as are cached
    /// (at least one).
    public func queryOptions(pages: Int?) -> QueryOptions<InfiniteData<Page, Param>> {
        var options = QueryOptions<InfiniteData<Page, Param>>(
            queryKey: queryKey, enabled: enabled, staleTime: staleTime, gcTime: gcTime, retry: retry,
            retryDelay: retryDelay, refetchOnMount: refetchOnMount, refetchOnFocus: refetchOnFocus,
            refetchOnReconnect: refetchOnReconnect, refetchInterval: refetchInterval, networkMode: networkMode,
            placeholderData: placeholderData, cancelOnUnsubscribe: cancelOnUnsubscribe,
            refetchIntervalInBackground: refetchIntervalInBackground, retryOnMount: retryOnMount, meta: meta,
            notifyOnChangeProps: notifyOnChangeProps, persister: persister
        )
        options.isSkipped = isSkipped
        guard !isSkipped else { return options }
        options.fetchBehavior = Self.behavior(
            queryFn: queryFn, initialPageParam: initialPageParam, getNext: nextParam,
            getPrevious: previousParam, maxPages: maxPages, pages: pages
        )
        return options
    }

    func hasNextPage(_ data: InfiniteData<Page, Param>?) -> Bool {
        guard let data, let last = data.pages.last, let param = data.pageParams.last else { return false }
        return nextParam(last, data.pages, param, data.pageParams) != nil
    }

    func hasPreviousPage(_ data: InfiniteData<Page, Param>?) -> Bool {
        guard let data, let previousParam, let first = data.pages.first, let param = data.pageParams.first else {
            return false
        }
        return previousParam(first, data.pages, param, data.pageParams) != nil
    }

    /// `getNextPageParam` with a nil cursor read as no page (B27).
    var nextParam: NextParam {
        let next = getNextPageParam
        return { noPageIfNil(next($0, $1, $2, $3)) }
    }

    /// `getPreviousPageParam` with a nil cursor read as no page (B27).
    var previousParam: PreviousParam? {
        guard let previous = getPreviousPageParam else { return nil }
        return { noPageIfNil(previous($0, $1, $2, $3)) }
    }

    private static func behavior(
        queryFn: @escaping @Sendable (InfiniteQueryFunctionContext<Param>) async throws -> Page,
        initialPageParam: Param,
        getNext: @escaping NextParam,
        getPrevious: PreviousParam?,
        maxPages: Int?,
        pages pageCount: Int?
    ) -> @Sendable (FetchContext<InfiniteData<Page, Param>>) async throws -> InfiniteData<Page, Param> {
        { context in
            let key = context.queryKey
            let client = context.client
            let meta = context.meta
            func fetchPage(_ param: Param, _ direction: FetchDirection) async throws -> Page {
                try await queryFn(.init(queryKey: key, pageParam: param, direction: direction, client: client, meta: meta))
            }
            /// Loads from `firstParam` forward until `count` pages or a nil next param (W3-10, B35).
            func fetchAll(from firstParam: Param, count: Int) async throws -> InfiniteData<Page, Param> {
                var pages: [Page] = []
                var params: [Param] = []
                var param = firstParam
                for index in 0..<max(count, 1) {
                    try Task.checkCancellation()
                    if index > 0 {
                        guard let next = getNext(pages[pages.count - 1], pages, params[params.count - 1], params) else {
                            break
                        }
                        param = next
                    }
                    pages.append(try await fetchPage(param, .forward))
                    params.append(param)
                }
                return InfiniteData(pages: pages, pageParams: params)
            }
            guard let old = context.data, let firstPage = old.pages.first, let lastPage = old.pages.last,
                  let firstParam = old.pageParams.first, let lastParam = old.pageParams.last else {
                return try await fetchAll(from: initialPageParam, count: pageCount ?? 1)
            }
            switch context.direction {
            case .forward:
                guard let param = getNext(lastPage, old.pages, lastParam, old.pageParams) else { return old }
                let page = try await fetchPage(param, .forward)
                var pages = old.pages + [page]
                var params = old.pageParams + [param]
                if let maxPages, maxPages > 0, pages.count > maxPages {
                    pages.removeFirst(pages.count - maxPages)
                    params.removeFirst(params.count - maxPages)
                }
                return InfiniteData(pages: pages, pageParams: params)
            case .backward:
                guard let getPrevious, let param = getPrevious(firstPage, old.pages, firstParam, old.pageParams) else {
                    return old
                }
                let page = try await fetchPage(param, .backward)
                var pages = [page] + old.pages
                var params = [param] + old.pageParams
                if let maxPages, maxPages > 0, pages.count > maxPages {
                    pages.removeLast(pages.count - maxPages)
                    params.removeLast(params.count - maxPages)
                }
                return InfiniteData(pages: pages, pageParams: params)
            case nil:
                return try await fetchAll(from: firstParam, count: pageCount ?? old.pages.count)
            }
        }
    }
}

/// The result of an infinite query: the plain result (via dynamic member lookup) plus paging state.
@dynamicMemberLookup
public struct InfiniteQueryResult<Page: Sendable, Param: Sendable>: Sendable {
    /// The underlying query result (`data`, `status`, `isLoading`, … are forwarded).
    public let base: QueryResult<InfiniteData<Page, Param>>
    /// True when `getNextPageParam` returns a param for the last page.
    public let hasNextPage: Bool
    /// True when `getPreviousPageParam` returns a param for the first page.
    public let hasPreviousPage: Bool
    let fetchNext: (@MainActor @Sendable () async -> Void)?
    let fetchPrevious: (@MainActor @Sendable () async -> Void)?

    /// Forwards to `base`.
    public subscript<Value>(dynamicMember keyPath: KeyPath<QueryResult<InfiniteData<Page, Param>>, Value>) -> Value {
        base[keyPath: keyPath]
    }

    // Named members, so `data`, `status`, … also resolve without `self.` (inside an extension or a closure),
    // where Swift does not apply dynamic member lookup. Everything else still comes through `base`.

    /// The loaded pages and their params; nil until the first page.
    public var data: InfiniteData<Page, Param>? { base.data }
    /// The last error, or nil.
    public var error: (any Error)? { base.error }
    /// Pending, error or success.
    public var status: QueryStatus { base.status }
    /// Fetching, paused or idle.
    public var fetchStatus: FetchStatus { base.fetchStatus }
    /// Clock time (ms) of the last data write.
    public var dataUpdatedAt: Int64 { base.dataUpdatedAt }
    /// True when the data is stale.
    public var isStale: Bool { base.isStale }
    /// True when no data has loaded yet.
    public var isPending: Bool { base.isPending }
    /// True when the last fetch succeeded.
    public var isSuccess: Bool { base.isSuccess }
    /// True when the last fetch failed.
    public var isError: Bool { base.isError }
    /// True while any fetch runs.
    public var isFetching: Bool { base.isFetching }
    /// True while the first load runs.
    public var isLoading: Bool { base.isLoading }
    /// True while a fetch runs with data already shown.
    public var isRefetching: Bool { base.isRefetching }

    /// True while the next page is loading.
    public var isFetchingNextPage: Bool { base.isFetching && base.fetchDirection == .forward }
    /// True while the previous page is loading.
    public var isFetchingPreviousPage: Bool { base.isFetching && base.fetchDirection == .backward }
    /// True when the last fetch error came from `fetchNextPage()`.
    public var isFetchNextPageError: Bool { base.isError && base.fetchDirection == .forward }
    /// True when the last fetch error came from `fetchPreviousPage()`.
    public var isFetchPreviousPageError: Bool { base.isError && base.fetchDirection == .backward }

    /// Loads and appends the next page (ignored while a fetch runs).
    @MainActor public func fetchNextPage() async { await fetchNext?() }
    /// Loads and prepends the previous page (ignored while a fetch runs).
    @MainActor public func fetchPreviousPage() async { await fetchPrevious?() }
    /// Refetches every loaded page.
    @MainActor public func refetch() async { await base.refetch() }

    /// A pending, idle result with no data.
    public static var empty: InfiniteQueryResult {
        InfiniteQueryResult(base: .empty, hasNextPage: false, hasPreviousPage: false, fetchNext: nil, fetchPrevious: nil)
    }
}

/// Watches an infinite query. Wraps a `QueryObserver` of `InfiniteData`.
@MainActor
@Observable
public final class InfiniteQueryObserver<Page: Sendable, Param: Sendable> {
    /// The plain observer underneath.
    @ObservationIgnored public let base: QueryObserver<InfiniteData<Page, Param>, InfiniteData<Page, Param>>
    /// The options as given.
    public private(set) var options: InfiniteQueryOptions<Page, Param>

    /// Creates an infinite observer.
    public init(client: QueryClient, options: InfiniteQueryOptions<Page, Param>) {
        self.options = options
        self.base = QueryObserver(client: client, options: options.queryOptions)
    }

    /// The current result (observable through the base observer).
    public var result: InfiniteQueryResult<Page, Param> {
        wrap(base.result, options: options)
    }

    /// Starts watching; `listener` gets every new result. The subscription keeps this observer alive.
    @discardableResult
    public func subscribe(_ listener: @escaping @MainActor (InfiniteQueryResult<Page, Param>) -> Void = { _ in }) -> QuerySubscription {
        base.subscribe { _ in listener(self.result) }
    }

    /// Replaces the options (a new key moves to that query).
    public func setOptions(_ options: InfiniteQueryOptions<Page, Param>) {
        self.options = options
        base.setOptions(options.queryOptions)
    }

    /// Appends the next page. Ignored while any fetch of this query runs (B37). With no pages yet it
    /// fetches the first page (D29).
    public func fetchNextPage() async {
        await fetchPage(.forward)
    }

    /// Prepends the previous page. Ignored while any fetch of this query runs.
    public func fetchPreviousPage() async {
        await fetchPage(.backward)
    }

    /// Refetches every loaded page in order (B35).
    public func refetch(cancelRefetch: Bool = true) async {
        await base.refetch(cancelRefetch: cancelRefetch)
    }

    /// W3-13: the result `options` would give now, without subscribing (the first frame of a screen).
    public func getOptimisticResult(_ options: InfiniteQueryOptions<Page, Param>) -> InfiniteQueryResult<Page, Param> {
        wrap(base.getOptimisticResult(options.queryOptions), options: options)
    }

    /// W3-13: fetches with `options` (even if the cached query was re-created) and returns the result.
    public func fetchOptimistic(_ options: InfiniteQueryOptions<Page, Param>) async throws -> InfiniteQueryResult<Page, Param> {
        wrap(try await base.fetchOptimistic(options.queryOptions), options: options)
    }

    private func wrap(
        _ base: QueryResult<InfiniteData<Page, Param>>, options: InfiniteQueryOptions<Page, Param>
    ) -> InfiniteQueryResult<Page, Param> {
        InfiniteQueryResult(
            base: base,
            hasNextPage: options.hasNextPage(base.isPlaceholderData ? nil : base.data),
            hasPreviousPage: options.hasPreviousPage(base.isPlaceholderData ? nil : base.data),
            fetchNext: { [weak self] in await self?.fetchNextPage() },
            fetchPrevious: { [weak self] in await self?.fetchPreviousPage() }
        )
    }

    private func fetchPage(_ direction: FetchDirection) async {
        guard base.query.state.fetchStatus == .idle else { return }
        let task = base.fetch(direction: direction, cancelRefetch: false)
        _ = try? await task.value
    }
}

/// An `Optional`, seen without its wrapped type (B27).
private protocol OptionalParam { var isNilParam: Bool { get } }

extension Optional: OptionalParam {
    fileprivate var isNilParam: Bool { if case .none = self { true } else { false } }
}

/// `nil` when the param is missing or is itself a nil optional (a nil cursor): TanStack's "no page" (B27).
private func noPageIfNil<Param>(_ param: Param?) -> Param? {
    guard let param else { return nil }
    if let optional = param as? any OptionalParam, optional.isNilParam { return nil }
    return param
}
