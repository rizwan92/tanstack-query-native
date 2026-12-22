import Foundation
import Observation

/// Which matching queries `invalidateQueries` refetches.
public enum RefetchType: Sendable, Hashable {
    /// Queries with observers (default).
    case active
    /// Queries without observers.
    case inactive
    /// Every matching query.
    case all
    /// None: only mark them invalidated.
    case none
}

/// The server-state cache: queries, mutations, defaults, and the focus / network / clock it runs on.
/// One client per app is the normal use. All members run on the main actor.
@MainActor
@Observable
public final class QueryClient {
    /// The query cache.
    @ObservationIgnored public let queryCache: QueryCache
    /// The mutation cache.
    @ObservationIgnored public let mutationCache: MutationCache
    /// The clock used for staleness, retries, polling and garbage collection.
    @ObservationIgnored public let clock: any QueryClock
    /// App focus (drives refetch on focus).
    @ObservationIgnored public let focusManager: FocusManager
    /// Network state (drives pausing and refetch on reconnect).
    @ObservationIgnored public let onlineManager: OnlineManager
    /// Batches the notifications of this client's observers and caches (W3-12).
    @ObservationIgnored public let notifyManager: NotifyManager
    /// Client-wide defaults.
    @ObservationIgnored public var defaultOptions: DefaultOptions
    @ObservationIgnored private var queryDefaults: [(key: QueryKey, defaults: QueryDefaults)] = []
    @ObservationIgnored private var mutationDefaults: [(key: QueryKey, defaults: MutationDefaults)] = []
    @ObservationIgnored private var managerSubscriptions: [QuerySubscription] = []
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored let restoreEndListeners = ListenerSet<Void>()

    /// W5-05: true while a persisted cache is being restored (`persistQueryClient` sets it). Observers do not
    /// fetch meanwhile; when it turns false they fetch by the normal rules. Observable from SwiftUI.
    public var isRestoring = false {
        didSet { if oldValue, !isRestoring { restoreEndListeners.emit(()) } }
    }

    /// Receives errors thrown by option hooks on a mutation's error path (`onError`, `onSettled`), which
    /// never replace the mutation's own error (D21). Default: none (the errors are dropped).
    public var errorHandler: (@MainActor (any Error) -> Void)? {
        get { mutationCache.errorHandler }
        set { mutationCache.errorHandler = newValue }
    }

    /// Creates a client. It starts listening to the focus and online managers at once (see `mount()`).
    /// `queryCacheConfig` and `mutationCacheConfig` hold callbacks for every query and mutation (W3-03, W3-05).
    public init(
        defaultOptions: DefaultOptions = DefaultOptions(),
        clock: any QueryClock = SystemQueryClock(),
        focusManager: FocusManager? = nil,
        onlineManager: OnlineManager? = nil,
        notifyManager: NotifyManager? = nil,
        queryCacheConfig: QueryCacheConfig = QueryCacheConfig(),
        mutationCacheConfig: MutationCacheConfig = MutationCacheConfig(),
        errorHandler: (@MainActor (any Error) -> Void)? = nil
    ) {
        let online = onlineManager ?? OnlineManager()
        let focus = focusManager ?? FocusManager()
        let notify = notifyManager ?? NotifyManager()
        self.defaultOptions = defaultOptions
        self.clock = clock
        self.focusManager = focus
        self.onlineManager = online
        self.notifyManager = notify
        self.queryCache = QueryCache(
            clock: clock, focusManager: focus, onlineManager: online, notifyManager: notify, config: queryCacheConfig
        )
        self.mutationCache = MutationCache(
            clock: clock, focusManager: focus, onlineManager: online, notifyManager: notify, config: mutationCacheConfig
        )
        self.mutationCache.errorHandler = errorHandler
        self.queryCache.client = self
        self.mutationCache.client = self
        mount()
    }

    /// Starts listening to the focus and online managers (called by `init`; safe to call again).
    public func mount() {
        guard managerSubscriptions.isEmpty else { return }
        managerSubscriptions = [
            focusManager.subscribe { [weak self] focused in
                guard focused, let self else { return }
                // W2-08: retries paused while unfocused continue (mutations first, as on reconnect).
                self.mutationCache.onFocus()
                self.queryCache.onFocus()
            },
            onlineManager.subscribe { [weak self] online in
                guard online, let self else { return }
                self.onReconnect()
            },
        ]
    }

    /// D26: on reconnect, paused mutations resume first; queries continue and refetch once they settle.
    private func onReconnect() {
        let previous = reconnectTask
        let mutations = mutationCache.resumePausedOnReconnect()
        reconnectTask = Task { [weak self] in
            await previous?.value
            await mutations.value
            guard let self, self.onlineManager.isOnline else { return }
            self.queryCache.onOnline()
        }
    }

    /// Stops listening to the focus and online managers.
    public func unmount() {
        managerSubscriptions.forEach { $0.cancel() }
        managerSubscriptions = []
    }

    // MARK: Defaults

    /// Sets defaults (including `queryFn`) for every query whose key starts with `prefixKey` (B23).
    /// Setting the same key again replaces its defaults.
    public func setQueryDefaults(_ prefixKey: QueryKey, _ defaults: QueryDefaults) {
        if let index = queryDefaults.firstIndex(where: { $0.key == prefixKey }) {
            queryDefaults[index].defaults = defaults
        } else {
            queryDefaults.append((prefixKey, defaults))
        }
    }

    /// W3-08: the defaults for `queryKey`, merged over every registration whose key is a prefix of it, in
    /// registration order (later registrations win). Client-wide defaults are not included.
    public func getQueryDefaults(_ queryKey: QueryKey) -> QueryDefaults {
        queryDefaults.filter { queryKey.starts(with: $0.key) }.reduce(QueryDefaults()) { $0.merging($1.defaults) }
    }

    /// Sets defaults for every mutation whose key starts with `prefixKey` (B45).
    public func setMutationDefaults(_ prefixKey: QueryKey, _ defaults: MutationDefaults) {
        if let index = mutationDefaults.firstIndex(where: { $0.key == prefixKey }) {
            mutationDefaults[index].defaults = defaults
        } else {
            mutationDefaults.append((prefixKey, defaults))
        }
    }

    /// W3-08: the mutation defaults for `mutationKey`, merged over every registration whose key is a prefix of
    /// it, in registration order. Client-wide defaults are not included.
    public func getMutationDefaults(_ mutationKey: QueryKey) -> MutationDefaults {
        mutationDefaults.filter { mutationKey.starts(with: $0.key) }
            .reduce(MutationDefaults()) { $0.merging($1.defaults) }
    }

    /// W3-08: `options` with every unset field taken from the key defaults, then the client defaults
    /// (`setQueryDefaults` over `defaultOptions.queries`). Fields set nowhere stay nil (built-in defaults such
    /// as `retry = 3` apply later, when the options are used).
    public func defaultQueryOptions<T: Sendable>(_ options: QueryOptions<T>) -> QueryOptions<T> {
        let defaults = defaultOptions.queries.merging(getQueryDefaults(options.queryKey))
        let erase: @MainActor @Sendable (CachedQuery<T>) -> any AnyQuery = { $0 }
        var merged = options
        merged.enabled = options.enabled ?? defaults.enabled?.map(erase)
        merged.staleTime = options.staleTime ?? defaults.staleTime?.map(erase)
        merged.gcTime = options.gcTime ?? defaults.gcTime
        merged.retry = options.retry ?? defaults.retry
        merged.retryDelay = options.retryDelay ?? defaults.retryDelay
        merged.refetchOnMount = options.refetchOnMount ?? defaults.refetchOnMount?.map(erase)
        merged.refetchOnFocus = options.refetchOnFocus ?? defaults.refetchOnFocus?.map(erase)
        merged.refetchOnReconnect = options.refetchOnReconnect ?? defaults.refetchOnReconnect?.map(erase)
        merged.refetchInterval = options.refetchInterval ?? defaults.refetchInterval?.map(erase)
        merged.networkMode = options.networkMode ?? defaults.networkMode
        merged.cancelOnUnsubscribe = options.cancelOnUnsubscribe ?? defaults.cancelOnUnsubscribe
        merged.refetchIntervalInBackground = options.refetchIntervalInBackground ?? defaults.refetchIntervalInBackground
        merged.retryOnMount = options.retryOnMount ?? defaults.retryOnMount
        merged.throwOnError = options.throwOnError ?? defaults.throwOnError?.map(erase)
        merged.meta = options.meta ?? defaults.meta
        merged.queryKeyHashFn = options.queryKeyHashFn ?? defaults.queryKeyHashFn
        merged.notifyOnChangeProps = options.notifyOnChangeProps ?? defaults.notifyOnChangeProps
        merged.persister = options.persister ?? defaults.persister.map(typedPersister)
        // W5-04: a persister makes `offlineFirst` the default network mode.
        if merged.networkMode == nil, merged.persister != nil { merged.networkMode = .offlineFirst }
        if merged.queryFn == nil, !options.isSkipped, options.fetchBehavior == nil, let anyFn = defaults.queryFn {
            merged.queryFn = { context in
                let value = try await anyFn(context)
                guard let typed = value as? T else {
                    throw QueryError.typeMismatch(expected: "\(T.self)", actual: "\(type(of: value))")
                }
                return typed
            }
        }
        if merged.structuralSharing == nil, let shared = defaults.structuralSharing {
            switch shared {
            case .enabled: merged.structuralSharing = .enabled
            case .disabled: merged.structuralSharing = .disabled
            case .custom(let fn):
                merged.structuralSharing = .custom { old, new in
                    let value = try fn(old.map { $0 as any Sendable }, new)
                    guard let typed = value as? T else {
                        throw QueryError.typeMismatch(expected: "\(T.self)", actual: "\(type(of: value))")
                    }
                    return typed
                }
            }
        }
        return merged
    }

    private func queryLayers(_ key: QueryKey) -> [QueryDefaults] {
        [defaultOptions.queries] + queryDefaults.filter { key.starts(with: $0.key) }.map(\.defaults)
    }

    /// The cache hash of `key` under the matching `queryKeyHashFn` defaults (W2-14).
    func queryHash(for key: QueryKey) -> String {
        let hashFn = queryLayers(key).reversed().lazy.compactMap(\.queryKeyHashFn).first
        return hashFn?(key) ?? key.hash
    }

    /// `imperative`: `fetchQuery`-style calls default to `retry = 0` (D13).
    func resolve<T: Sendable>(_ given: QueryOptions<T>, imperative: Bool = false) -> ResolvedQueryOptions<T> {
        let options = defaultQueryOptions(given)
        var fetchFn: (@Sendable (FetchContext<T>) async throws -> T)?
        if options.isSkipped {
            fetchFn = nil
        } else if let behavior = options.fetchBehavior {
            fetchFn = behavior
        } else if let queryFn = options.queryFn {
            fetchFn = { context in
                try await queryFn(QueryFunctionContext(
                    queryKey: context.queryKey, client: context.client, meta: context.meta, queryHash: context.queryHash
                ))
            }
        }
        if let persister = options.persister, let inner = fetchFn {
            fetchFn = { context in
                try await persister(
                    { _ in try await inner(context) },
                    QueryFunctionContext(
                    queryKey: context.queryKey, client: context.client, meta: context.meta, queryHash: context.queryHash
                )
                )
            }
        }
        let staleTime = options.staleTime ?? .zero
        let interval = options.refetchInterval
        let retryDelay = options.retryDelay ?? .exponential
        // W2-15: fixed durations are checked at the call; function results when they are evaluated.
        _ = staleTime.fixedValue?.validated()
        _ = interval?.fixedValue?.validated("refetchInterval")
        retryDelay.validate()
        return ResolvedQueryOptions(
            queryKey: options.queryKey,
            queryHash: options.queryKeyHashFn?(options.queryKey) ?? options.queryKey.hash,
            fetchFn: fetchFn,
            isSkipped: options.isSkipped,
            enabled: options.enabled ?? true,
            staleTime: staleTime,
            gcTime: (options.gcTime ?? .minutes(5)).validated("gcTime"),
            retry: options.retry ?? (imperative ? 0 : 3),
            retryDelay: retryDelay,
            refetchOnMount: options.refetchOnMount ?? .ifStale,
            refetchOnFocus: options.refetchOnFocus ?? .ifStale,
            refetchOnReconnect: options.refetchOnReconnect ?? .ifStale,
            refetchInterval: interval,
            refetchIntervalInBackground: options.refetchIntervalInBackground ?? false,
            networkMode: options.networkMode ?? .online,
            initialData: options.initialData,
            initialDataUpdatedAt: options.initialDataUpdatedAt,
            placeholderData: options.placeholderData,
            cancelOnUnsubscribe: options.cancelOnUnsubscribe ?? false,
            retryOnMount: options.retryOnMount ?? true,
            throwOnError: options.throwOnError ?? false,
            meta: options.meta,
            structuralSharing: options.structuralSharing ?? .enabled,
            notifyOnChangeProps: options.notifyOnChangeProps ?? .all
        )
    }

    func resolve<Data, Variables, Context>(
        _ options: MutationOptions<Data, Variables, Context>
    ) -> ResolvedMutationOptions<Data, Variables, Context> {
        var layers = [defaultOptions.mutations]
        if let key = options.mutationKey {
            layers += mutationDefaults.filter { key.starts(with: $0.key) }.map(\.defaults)
        }
        layers.append(MutationDefaults(
            retry: options.retry, retryDelay: options.retryDelay, networkMode: options.networkMode,
            gcTime: options.gcTime, meta: options.meta
        ))
        func pick<V>(_ keyPath: KeyPath<MutationDefaults, V?>) -> V? {
            for layer in layers.reversed() { if let value = layer[keyPath: keyPath] { return value } }
            return nil
        }
        var fn = options.mutationFn
        if fn == nil, let anyFn = layers.reversed().lazy.compactMap(\.mutationFn).first {
            fn = { variables, context in
                let value = try await anyFn(variables, context)
                guard let typed = value as? Data else {
                    throw QueryError.typeMismatch(expected: "\(Data.self)", actual: "\(type(of: value))")
                }
                return typed
            }
        }
        let retryDelay = pick(\.retryDelay) ?? .exponential
        retryDelay.validate()
        return ResolvedMutationOptions(
            options: options,
            mutationFn: fn,
            meta: pick(\.meta),
            retry: pick(\.retry) ?? 0,
            retryDelay: retryDelay,
            networkMode: pick(\.networkMode) ?? .online,
            gcTime: (pick(\.gcTime) ?? .minutes(5)).validated("gcTime")
        )
    }

    // MARK: Reading and writing data

    /// The cached data for `key`, or nil. Never fetches (B24).
    public func getQueryData<T: Sendable>(_ key: QueryKey, as type: T.Type = T.self) -> T? {
        queryCache.query(key, as: T.self)?.state.data
    }

    /// The cached state for `key`, or nil.
    public func getQueryState<T: Sendable>(_ key: QueryKey, as type: T.Type = T.self) -> QueryState<T>? {
        queryCache.query(key, as: T.self)?.state
    }

    /// Writes data (creates the query if missing). The updater gets the old data;
    /// returning nil leaves the query unchanged (B25). Returns the new data.
    /// `updatedAt` (clock ms) is when the data was fetched, for a copy restored from disk; default: now.
    @discardableResult
    public func setQueryData<T: Sendable>(
        _ key: QueryKey,
        as type: T.Type = T.self,
        updatedAt: Int64? = nil,
        updater: (T?) -> T?
    ) -> T? {
        let existing = queryCache.query(key, as: T.self)
        guard let newData = updater(existing?.state.data) else { return nil }
        let query = existing ?? queryCache.build(resolve(QueryOptions<T>(queryKey: key)))
        query.setData(newData, updatedAt: updatedAt)
        return newData
    }

    /// Writes `data` (creates the query if missing); `updatedAt` as above.
    public func setQueryData<T: Sendable>(_ key: QueryKey, _ data: T, updatedAt: Int64? = nil) {
        setQueryData(key, as: T.self, updatedAt: updatedAt) { _ in data }
    }

    /// W3-07: the key and data of every matching query with data type `T`, oldest first (queries of other data
    /// types are skipped). Never creates queries.
    public func getQueriesData<T: Sendable>(
        _ filters: QueryFilters, as type: T.Type = T.self
    ) -> [(queryKey: QueryKey, data: T?)] {
        queryCache.findAllManaged(filters).compactMap { query in
            (query as? CachedQuery<T>).map { ($0.queryKey, $0.state.data) }
        }
    }

    /// W3-07: runs `updater` on every matching query with data type `T` (like `setQueryData`; nil leaves a query
    /// unchanged) and returns each key with its new data. Never creates queries.
    @discardableResult
    public func setQueriesData<T: Sendable>(
        _ filters: QueryFilters, as type: T.Type = T.self, updatedAt: Int64? = nil, updater: (T?) -> T?
    ) -> [(queryKey: QueryKey, data: T?)] {
        let matching = queryCache.findAllManaged(filters).compactMap { $0 as? CachedQuery<T> }
        return notifyManager.batch {
            matching.map { query in
                guard let data = updater(query.state.data) else { return (query.queryKey, nil) }
                query.setData(data, updatedAt: updatedAt)
                return (query.queryKey, data)
            }
        }
    }

    /// W3-07: writes `data` into every matching query with data type `T`. Never creates queries.
    @discardableResult
    public func setQueriesData<T: Sendable>(_ filters: QueryFilters, _ data: T) -> [(queryKey: QueryKey, data: T?)] {
        setQueriesData(filters, as: T.self) { _ in data }
    }

    /// Returns cached data if fresh, else fetches (deduplicated) and returns it or throws (B26).
    /// Retries default to 0 unless the options or defaults set `retry` (D13).
    public func fetchQuery<T: Sendable>(_ options: QueryOptions<T>) async throws -> T {
        try await fetchQuery(options, select: { $0 })
    }

    /// `fetchQuery` that returns `select(data)` (the cache keeps the raw data). A `.skip` query function returns
    /// fresh or static cached data; otherwise it throws `missingQueryFunction` and the query goes to `error`,
    /// keeping its data (W2-03).
    public func fetchQuery<T: Sendable, S>(
        _ options: QueryOptions<T>, select: @Sendable (T) throws -> S
    ) async throws -> S {
        let resolved = resolve(options, imperative: true)
        let query = queryCache.build(resolved)
        if let data = query.state.data, !query.isStale(staleTime: resolved.staleTime(query)) {
            return try select(data)
        }
        return try select(await query.fetch(options: resolved).value)
    }

    /// Like `fetchQuery`, but never throws and returns nothing.
    public func prefetchQuery<T: Sendable>(_ options: QueryOptions<T>) async {
        _ = try? await fetchQuery(options)
    }

    /// Returns cached data if any (fresh or stale), else fetches. With `revalidateIfStale` (W3-10), stale cached
    /// data is returned at once and refetched in the background.
    public func ensureQueryData<T: Sendable>(_ options: QueryOptions<T>, revalidateIfStale: Bool = false) async throws -> T {
        let resolved = resolve(options, imperative: true)
        let query = queryCache.build(resolved)
        if let data = query.state.data {
            if revalidateIfStale, !resolved.isSkipped, query.isStale(staleTime: resolved.staleTime(query)) {
                query.fetch(options: resolved)
            }
            return data
        }
        if resolved.isSkipped { throw QueryError.missingQueryFunction(options.queryKey) }
        return try await query.fetch(options: resolved).value
    }

    // MARK: Infinite queries (W3-10)

    /// `fetchQuery` for an infinite query. Without cached pages it loads the first page, then up to `pages`
    /// pages in all with `getNextPageParam` (stopping early at nil). A stale cache is refetched page by page.
    public func fetchInfiniteQuery<Page: Sendable, Param: Sendable>(
        _ options: InfiniteQueryOptions<Page, Param>, pages: Int? = nil
    ) async throws -> InfiniteData<Page, Param> {
        try await fetchQuery(options.queryOptions(pages: pages))
    }

    /// Like `fetchInfiniteQuery`, but never throws and returns nothing.
    public func prefetchInfiniteQuery<Page: Sendable, Param: Sendable>(
        _ options: InfiniteQueryOptions<Page, Param>, pages: Int? = nil
    ) async {
        _ = try? await fetchInfiniteQuery(options, pages: pages)
    }

    /// `ensureQueryData` for an infinite query: cached pages if any (refetched in the background when stale and
    /// `revalidateIfStale`), else `fetchInfiniteQuery(options, pages:)`.
    public func ensureInfiniteQueryData<Page: Sendable, Param: Sendable>(
        _ options: InfiniteQueryOptions<Page, Param>, pages: Int? = nil, revalidateIfStale: Bool = false
    ) async throws -> InfiniteData<Page, Param> {
        try await ensureQueryData(options.queryOptions(pages: pages), revalidateIfStale: revalidateIfStale)
    }

    // MARK: Bulk operations

    /// Marks matching queries invalidated and refetches them by `refetchType` (default `.active`).
    /// Returns when those refetches finish (B27).
    public func invalidateQueries(_ filters: QueryFilters = QueryFilters(), refetchType: RefetchType = .active) async {
        try? await invalidate(filters, refetchType: refetchType, throwOnError: false)
    }

    /// `invalidateQueries` that throws the first refetch error when `throwOnError` is true (W2-05).
    public func invalidateQueries(
        _ filters: QueryFilters = QueryFilters(), refetchType: RefetchType = .active, throwOnError: Bool
    ) async throws {
        try await invalidate(filters, refetchType: refetchType, throwOnError: throwOnError)
    }

    private func invalidate(_ filters: QueryFilters, refetchType: RefetchType, throwOnError: Bool) async throws {
        let matching = queryCache.findAllManaged(filters)
        matching.forEach { $0.invalidate() }
        let toRefetch: [any ManagedQuery]
        switch refetchType {
        case .none: return
        case .active: toRefetch = matching.filter { $0.isActive }
        case .inactive: toRefetch = matching.filter { !$0.isActive }
        case .all: toRefetch = matching
        }
        try await refetch(toRefetch, cancelRefetch: true, throwOnError: throwOnError)
    }

    /// `invalidateQueries` for a key prefix (or exact key).
    public func invalidateQueries(_ queryKey: QueryKey, exact: Bool = false, refetchType: RefetchType = .active) async {
        await invalidateQueries(QueryFilters(queryKey: queryKey, exact: exact), refetchType: refetchType)
    }

    /// Refetches matching queries without invalidating them (B28). With no `type` it refetches active and
    /// inactive queries, skipping disabled ones, ones without a query function (D24) and static ones (W2-01).
    public func refetchQueries(_ filters: QueryFilters = QueryFilters(), cancelRefetch: Bool = true) async {
        try? await refetch(queryCache.findAllManaged(filters), cancelRefetch: cancelRefetch, throwOnError: false)
    }

    /// `refetchQueries` that throws the first refetch error when `throwOnError` is true (W2-05).
    public func refetchQueries(
        _ filters: QueryFilters = QueryFilters(), cancelRefetch: Bool = true, throwOnError: Bool
    ) async throws {
        try await refetch(queryCache.findAllManaged(filters), cancelRefetch: cancelRefetch, throwOnError: throwOnError)
    }

    /// `refetchQueries` for a key prefix (or exact key).
    public func refetchQueries(_ queryKey: QueryKey, exact: Bool = false) async {
        await refetchQueries(QueryFilters(queryKey: queryKey, exact: exact))
    }

    /// Starts the refetches and waits for them, except for paused ones (offline), which return at once.
    private func refetch(_ queries: [any ManagedQuery], cancelRefetch: Bool, throwOnError: Bool) async throws {
        var tasks: [Task<(any Error)?, Never>] = []
        for query in queries where !query.isDisabled && !query.isStatic {
            let task = query.startRefetch(cancelRefetch: cancelRefetch)
            if query.fetchStatus != .paused { tasks.append(task) }
        }
        var firstError: (any Error)?
        for task in tasks {
            if let error = await task.value, firstError == nil { firstError = error }
        }
        if throwOnError, let firstError { throw firstError }
    }

    /// Cancels running fetches of matching queries. With `revert` (default) each returns to its state before the
    /// fetch (B16); with `revert = false` it keeps its state as it is now (W3-09). Either way it ends `idle`, with
    /// no cancellation error in the state (D30).
    public func cancelQueries(_ filters: QueryFilters = QueryFilters(), revert: Bool = true) async {
        notifyManager.batch {
            queryCache.findAllManaged(filters).forEach { $0.cancel(revert: revert) }
        }
    }

    /// `cancelQueries` for a key prefix (or exact key).
    public func cancelQueries(_ queryKey: QueryKey, exact: Bool = false, revert: Bool = true) async {
        await cancelQueries(QueryFilters(queryKey: queryKey, exact: exact), revert: revert)
    }

    /// Removes matching queries from the cache (B29). Their observers move to a fresh query.
    public func removeQueries(_ filters: QueryFilters = QueryFilters()) {
        notifyManager.batch {
            queryCache.findAllManaged(filters).forEach { queryCache.remove($0) }
        }
    }

    /// `removeQueries` for a key prefix (or exact key).
    public func removeQueries(_ queryKey: QueryKey, exact: Bool = false) {
        removeQueries(QueryFilters(queryKey: queryKey, exact: exact))
    }

    /// Puts matching queries back to their initial state and refetches the active ones (B30).
    public func resetQueries(_ filters: QueryFilters = QueryFilters()) async {
        try? await resetQueries(filters, throwOnError: false)
    }

    /// `resetQueries` that throws the first refetch error when `throwOnError` is true (W2-05).
    public func resetQueries(_ filters: QueryFilters = QueryFilters(), throwOnError: Bool) async throws {
        let matching = queryCache.findAllManaged(filters)
        matching.forEach { $0.reset() }
        try await refetch(matching.filter { $0.isActive }, cancelRefetch: true, throwOnError: throwOnError)
    }

    /// `resetQueries` for a key prefix (or exact key).
    public func resetQueries(_ queryKey: QueryKey, exact: Bool = false) async {
        await resetQueries(QueryFilters(queryKey: queryKey, exact: exact))
    }

    /// Number of matching queries that are fetching. Observable from SwiftUI (B32).
    public func isFetching(_ filters: QueryFilters = QueryFilters()) -> Int {
        queryCache.findAllManaged(filters).filter { $0.fetchStatus == .fetching }.count
    }

    /// Number of matching mutations that are pending. Observable from SwiftUI (B32).
    public func isMutating(_ filters: MutationFilters = MutationFilters()) -> Int {
        mutationCache.findAllManaged(filters).filter { $0.status == .pending }.count
    }

    /// W3-06: `select` of every matching mutation in the cache, oldest first (TanStack `useMutationState`).
    public func mutationState<R>(
        _ filters: MutationFilters = MutationFilters(), select: (any AnyMutation) -> R
    ) -> [R] {
        mutationCache.findAllManaged(filters).map { select($0) }
    }

    /// W3-06: the type-erased state of every matching mutation in the cache, oldest first.
    public func mutationState(_ filters: MutationFilters = MutationFilters()) -> [AnyMutationState] {
        mutationState(filters) { $0.anyState }
    }

    /// W3-06: a stream of `mutationState(filters, select:)`: the current value, then every change. With
    /// `Equatable` results, an unchanged array is not sent again.
    public func watchMutationState<R: Sendable>(
        _ filters: MutationFilters = MutationFilters(),
        select: @escaping @MainActor @Sendable (any AnyMutation) -> R
    ) -> QueryStream<[R]> {
        QueryStream { [self] emit in
            var last = mutationState(filters, select: select)
            emit(last)
            return mutationCache.subscribe { [weak self] in
                guard let value = self?.mutationState(filters, select: select) else { return }
                if dynamicEquals(value, last) { return }
                last = value
                emit(value)
            }
        }
    }

    /// W3-06: a stream of the type-erased states of the matching mutations.
    public func watchMutationState(_ filters: MutationFilters = MutationFilters()) -> QueryStream<[AnyMutationState]> {
        watchMutationState(filters) { $0.anyState }
    }

    /// Runs paused mutations now and returns when they settle (B43). Offline it does nothing: they stay
    /// paused and run on reconnect (D33).
    public func resumePausedMutations() async {
        guard onlineManager.isOnline else { return }
        await mutationCache.resumePaused()
    }

    /// Removes every query and mutation.
    public func clear() {
        notifyManager.batch {
            queryCache.clear()
            mutationCache.clear()
        }
    }

    // MARK: Streams (UIKit, TCA, plain Swift)

    /// A stream of results for `options`: the current result, then every change.
    /// Each iteration subscribes its own observer and unsubscribes when the iteration ends.
    public func watch<T: Sendable>(_ options: QueryOptions<T>) -> QueryStream<QueryResult<T>> {
        QueryStream { [self] emit in
            let observer = QueryObserver(client: self, options: options)
            emit(observer.result)
            return observer.subscribe(emit)
        }
    }

    /// A stream of selected results for `options`.
    public func watch<T: Sendable, S: Sendable>(
        _ options: QueryOptions<T>, select: @escaping @Sendable (T) throws -> S
    ) -> QueryStream<QueryResult<S>> {
        QueryStream { [self] emit in
            let observer = QueryObserver(client: self, options: options, select: select)
            emit(observer.result)
            return observer.subscribe(emit)
        }
    }

    /// A stream of results for an infinite query.
    public func watch<Page: Sendable, Param: Sendable>(
        _ options: InfiniteQueryOptions<Page, Param>
    ) -> QueryStream<InfiniteQueryResult<Page, Param>> {
        QueryStream { [self] emit in
            let observer = InfiniteQueryObserver(client: self, options: options)
            emit(observer.result)
            return observer.subscribe(emit)
        }
    }

    /// A stream of `isFetching(filters)`: the current count, then every change.
    public func watchIsFetching(_ filters: QueryFilters = QueryFilters()) -> QueryStream<Int> {
        QueryStream { [self] emit in
            var last = isFetching(filters)
            emit(last)
            return queryCache.subscribe { [weak self] in
                guard let value = self?.isFetching(filters), value != last else { return }
                last = value
                emit(value)
            }
        }
    }

    /// A stream of `isMutating(filters)`: the current count, then every change.
    public func watchIsMutating(_ filters: MutationFilters = MutationFilters()) -> QueryStream<Int> {
        QueryStream { [self] emit in
            var last = isMutating(filters)
            emit(last)
            return mutationCache.subscribe { [weak self] in
                guard let value = self?.isMutating(filters), value != last else { return }
                last = value
                emit(value)
            }
        }
    }
}
