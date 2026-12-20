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
}

/// Options for a paged ("load more") query.
public struct InfiniteQueryOptions<Page: Sendable, Param: Sendable>: Sendable {
    /// Computes the param after `lastPage`; `nil` = no next page.
    public typealias NextParam = @Sendable (_ lastPage: Page, _ allPages: [Page], _ lastPageParam: Param, _ allPageParams: [Param]) -> Param?
    /// Computes the param before `firstPage`; `nil` = no previous page.
    public typealias PreviousParam = @Sendable (_ firstPage: Page, _ allPages: [Page], _ firstPageParam: Param, _ allPageParams: [Param]) -> Param?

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
    /// See `QueryOptions.enabled`.
    public var enabled: Bool?
    /// See `QueryOptions.staleTime`.
    public var staleTime: QueryDuration?
    /// See `QueryOptions.gcTime`.
    public var gcTime: QueryDuration?
    /// See `QueryOptions.retry`.
    public var retry: RetryPolicy?
    /// See `QueryOptions.retryDelay`.
    public var retryDelay: RetryDelay?
    /// See `QueryOptions.refetchOnMount`.
    public var refetchOnMount: RefetchTrigger?
    /// See `QueryOptions.refetchOnFocus`.
    public var refetchOnFocus: RefetchTrigger?
    /// See `QueryOptions.refetchOnReconnect`.
    public var refetchOnReconnect: RefetchTrigger?
    /// See `QueryOptions.refetchInterval`.
    public var refetchInterval: QueryDuration?
    /// See `QueryOptions.networkMode`.
    public var networkMode: NetworkMode?
    /// See `QueryOptions.placeholderData`.
    public var placeholderData: PlaceholderData<InfiniteData<Page, Param>>?
    /// See `QueryOptions.cancelOnUnsubscribe`.
    public var cancelOnUnsubscribe: Bool?

    /// Creates infinite query options.
    public init(
        queryKey: QueryKey,
        initialPageParam: Param,
        getNextPageParam: @escaping NextParam,
        getPreviousPageParam: PreviousParam? = nil,
        maxPages: Int? = nil,
        enabled: Bool? = nil,
        staleTime: QueryDuration? = nil,
        gcTime: QueryDuration? = nil,
        retry: RetryPolicy? = nil,
        retryDelay: RetryDelay? = nil,
        refetchOnMount: RefetchTrigger? = nil,
        refetchOnFocus: RefetchTrigger? = nil,
        refetchOnReconnect: RefetchTrigger? = nil,
        refetchInterval: QueryDuration? = nil,
        networkMode: NetworkMode? = nil,
        placeholderData: PlaceholderData<InfiniteData<Page, Param>>? = nil,
        cancelOnUnsubscribe: Bool? = nil,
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
    }

    /// The equivalent plain query options (usable with `fetchQuery`, `prefetchQuery`, `getQueryData`).
    public var queryOptions: QueryOptions<InfiniteData<Page, Param>> {
        var options = QueryOptions<InfiniteData<Page, Param>>(
            queryKey: queryKey, enabled: enabled, staleTime: staleTime, gcTime: gcTime, retry: retry,
            retryDelay: retryDelay, refetchOnMount: refetchOnMount, refetchOnFocus: refetchOnFocus,
            refetchOnReconnect: refetchOnReconnect, refetchInterval: refetchInterval, networkMode: networkMode,
            placeholderData: placeholderData, cancelOnUnsubscribe: cancelOnUnsubscribe
        )
        options.fetchBehavior = Self.behavior(
            queryFn: queryFn, initialPageParam: initialPageParam, getNext: getNextPageParam,
            getPrevious: getPreviousPageParam, maxPages: maxPages
        )
        return options
    }

    func hasNextPage(_ data: InfiniteData<Page, Param>?) -> Bool {
        guard let data, let last = data.pages.last, let param = data.pageParams.last else { return false }
        return getNextPageParam(last, data.pages, param, data.pageParams) != nil
    }

    func hasPreviousPage(_ data: InfiniteData<Page, Param>?) -> Bool {
        guard let data, let getPreviousPageParam, let first = data.pages.first, let param = data.pageParams.first else {
            return false
        }
        return getPreviousPageParam(first, data.pages, param, data.pageParams) != nil
    }

    private static func behavior(
        queryFn: @escaping @Sendable (InfiniteQueryFunctionContext<Param>) async throws -> Page,
        initialPageParam: Param,
        getNext: @escaping NextParam,
        getPrevious: PreviousParam?,
        maxPages: Int?
    ) -> @Sendable (FetchContext<InfiniteData<Page, Param>>) async throws -> InfiniteData<Page, Param> {
        { context in
            let key = context.queryKey
            guard let old = context.data, let firstPage = old.pages.first, let lastPage = old.pages.last,
                  let firstParam = old.pageParams.first, let lastParam = old.pageParams.last else {
                let page = try await queryFn(.init(queryKey: key, pageParam: initialPageParam, direction: .forward))
                return InfiniteData(pages: [page], pageParams: [initialPageParam])
            }
            switch context.direction {
            case .forward:
                guard let param = getNext(lastPage, old.pages, lastParam, old.pageParams) else { return old }
                let page = try await queryFn(.init(queryKey: key, pageParam: param, direction: .forward))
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
                let page = try await queryFn(.init(queryKey: key, pageParam: param, direction: .backward))
                var pages = [page] + old.pages
                var params = [param] + old.pageParams
                if let maxPages, maxPages > 0, pages.count > maxPages {
                    pages.removeLast(pages.count - maxPages)
                    params.removeLast(params.count - maxPages)
                }
                return InfiniteData(pages: pages, pageParams: params)
            case nil:
                var pages: [Page] = []
                var params: [Param] = []
                var param = firstParam
                for index in 0..<old.pages.count {
                    try Task.checkCancellation()
                    if index > 0 {
                        guard let next = getNext(pages[pages.count - 1], pages, params[params.count - 1], params) else {
                            break
                        }
                        param = next
                    }
                    pages.append(try await queryFn(.init(queryKey: key, pageParam: param, direction: .forward)))
                    params.append(param)
                }
                return InfiniteData(pages: pages, pageParams: params)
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
        let base = self.base.result
        return InfiniteQueryResult(
            base: base,
            hasNextPage: options.hasNextPage(base.isPlaceholderData ? nil : base.data),
            hasPreviousPage: options.hasPreviousPage(base.isPlaceholderData ? nil : base.data),
            fetchNext: { [weak self] in await self?.fetchNextPage() },
            fetchPrevious: { [weak self] in await self?.fetchPreviousPage() }
        )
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

    private func fetchPage(_ direction: FetchDirection) async {
        guard base.query.state.fetchStatus == .idle else { return }
        let task = base.fetch(direction: direction, cancelRefetch: false)
        _ = try? await task.value
    }
}
