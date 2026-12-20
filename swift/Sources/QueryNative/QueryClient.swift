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
    /// Client-wide defaults.
    @ObservationIgnored public var defaultOptions: DefaultOptions
    @ObservationIgnored private var queryDefaults: [(key: QueryKey, defaults: QueryDefaults)] = []
    @ObservationIgnored private var mutationDefaults: [(key: QueryKey, defaults: MutationDefaults)] = []
    @ObservationIgnored private var managerSubscriptions: [QuerySubscription] = []
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?

    /// Receives errors thrown by option hooks on a mutation's error path (`onError`, `onSettled`), which
    /// never replace the mutation's own error (D21). Default: none (the errors are dropped).
    public var errorHandler: (@MainActor (any Error) -> Void)? {
        get { mutationCache.errorHandler }
        set { mutationCache.errorHandler = newValue }
    }

    /// Creates a client. It starts listening to the focus and online managers at once (see `mount()`).
    public init(
        defaultOptions: DefaultOptions = DefaultOptions(),
        clock: any QueryClock = SystemQueryClock(),
        focusManager: FocusManager? = nil,
        onlineManager: OnlineManager? = nil,
        errorHandler: (@MainActor (any Error) -> Void)? = nil
    ) {
        let online = onlineManager ?? OnlineManager()
        self.defaultOptions = defaultOptions
        self.clock = clock
        self.focusManager = focusManager ?? FocusManager()
        self.onlineManager = online
        self.queryCache = QueryCache(clock: clock, onlineManager: online)
        self.mutationCache = MutationCache(clock: clock, onlineManager: online)
        self.mutationCache.errorHandler = errorHandler
        mount()
    }

    /// Starts listening to the focus and online managers (called by `init`; safe to call again).
    public func mount() {
        guard managerSubscriptions.isEmpty else { return }
        managerSubscriptions = [
            focusManager.subscribe { [weak self] focused in
                if focused { self?.queryCache.onFocus() }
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

    /// The defaults registered for exactly `prefixKey`.
    public func getQueryDefaults(_ prefixKey: QueryKey) -> QueryDefaults? {
        queryDefaults.first { $0.key == prefixKey }?.defaults
    }

    /// Sets defaults for every mutation whose key starts with `prefixKey` (B45).
    public func setMutationDefaults(_ prefixKey: QueryKey, _ defaults: MutationDefaults) {
        if let index = mutationDefaults.firstIndex(where: { $0.key == prefixKey }) {
            mutationDefaults[index].defaults = defaults
        } else {
            mutationDefaults.append((prefixKey, defaults))
        }
    }

    /// The mutation defaults registered for exactly `prefixKey`.
    public func getMutationDefaults(_ prefixKey: QueryKey) -> MutationDefaults? {
        mutationDefaults.first { $0.key == prefixKey }?.defaults
    }

    /// `imperative`: `fetchQuery`-style calls default to `retry = 0` (D13).
    func resolve<T: Sendable>(_ options: QueryOptions<T>, imperative: Bool = false) -> ResolvedQueryOptions<T> {
        let layers = [defaultOptions.queries]
            + queryDefaults.filter { options.queryKey.starts(with: $0.key) }.map(\.defaults)
            + [options.overrides]
        func pick<V>(_ keyPath: KeyPath<QueryDefaults, V?>) -> V? {
            for layer in layers.reversed() { if let value = layer[keyPath: keyPath] { return value } }
            return nil
        }
        var fetchFn: (@Sendable (FetchContext<T>) async throws -> T)?
        if let behavior = options.fetchBehavior {
            fetchFn = behavior
        } else if let queryFn = options.queryFn {
            fetchFn = { context in try await queryFn(QueryFunctionContext(queryKey: context.queryKey)) }
        } else if let anyFn = layers.reversed().lazy.compactMap(\.queryFn).first {
            fetchFn = { context in
                let value = try await anyFn(QueryFunctionContext(queryKey: context.queryKey))
                guard let typed = value as? T else {
                    throw QueryError.typeMismatch(expected: "\(T.self)", actual: "\(type(of: value))")
                }
                return typed
            }
        }
        return ResolvedQueryOptions(
            queryKey: options.queryKey,
            fetchFn: fetchFn,
            enabled: pick(\.enabled) ?? true,
            staleTime: pick(\.staleTime) ?? .zero,
            gcTime: pick(\.gcTime) ?? .minutes(5),
            retry: pick(\.retry) ?? (imperative ? 0 : 3),
            retryDelay: pick(\.retryDelay) ?? .exponential,
            refetchOnMount: pick(\.refetchOnMount) ?? .ifStale,
            refetchOnFocus: pick(\.refetchOnFocus) ?? .ifStale,
            refetchOnReconnect: pick(\.refetchOnReconnect) ?? .ifStale,
            refetchInterval: pick(\.refetchInterval),
            networkMode: pick(\.networkMode) ?? .online,
            initialData: options.initialData,
            initialDataUpdatedAt: options.initialDataUpdatedAt,
            placeholderData: options.placeholderData,
            cancelOnUnsubscribe: pick(\.cancelOnUnsubscribe) ?? false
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
            retry: options.retry, retryDelay: options.retryDelay, networkMode: options.networkMode, gcTime: options.gcTime
        ))
        func pick<V>(_ keyPath: KeyPath<MutationDefaults, V?>) -> V? {
            for layer in layers.reversed() { if let value = layer[keyPath: keyPath] { return value } }
            return nil
        }
        var fn = options.mutationFn
        if fn == nil, let anyFn = layers.reversed().lazy.compactMap(\.mutationFn).first {
            fn = { variables in
                let value = try await anyFn(variables)
                guard let typed = value as? Data else {
                    throw QueryError.typeMismatch(expected: "\(Data.self)", actual: "\(type(of: value))")
                }
                return typed
            }
        }
        return ResolvedMutationOptions(
            options: options,
            mutationFn: fn,
            retry: pick(\.retry) ?? 0,
            retryDelay: pick(\.retryDelay) ?? .exponential,
            networkMode: pick(\.networkMode) ?? .online,
            gcTime: pick(\.gcTime) ?? .minutes(5)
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

    /// Writes data now (creates the query if missing). The updater gets the old data;
    /// returning nil leaves the query unchanged (B25). Returns the new data.
    @discardableResult
    public func setQueryData<T: Sendable>(
        _ key: QueryKey,
        as type: T.Type = T.self,
        updater: (T?) -> T?
    ) -> T? {
        let existing = queryCache.query(key, as: T.self)
        guard let newData = updater(existing?.state.data) else { return nil }
        let query = existing ?? queryCache.build(resolve(QueryOptions<T>(queryKey: key)))
        query.setData(newData)
        return newData
    }

    /// Writes `data` now (creates the query if missing).
    public func setQueryData<T: Sendable>(_ key: QueryKey, _ data: T) {
        setQueryData(key, as: T.self) { _ in data }
    }

    /// Returns cached data if fresh, else fetches (deduplicated) and returns it or throws (B26).
    /// Retries default to 0 unless the options or defaults set `retry` (D13).
    public func fetchQuery<T: Sendable>(_ options: QueryOptions<T>) async throws -> T {
        let resolved = resolve(options, imperative: true)
        let query = queryCache.build(resolved)
        if let data = query.state.data, !query.isStale(staleTime: resolved.staleTime) {
            return data
        }
        return try await query.fetch(options: resolved).value
    }

    /// Like `fetchQuery`, but never throws and returns nothing.
    public func prefetchQuery<T: Sendable>(_ options: QueryOptions<T>) async {
        _ = try? await fetchQuery(options)
    }

    /// Returns cached data if any (fresh or stale), else fetches.
    public func ensureQueryData<T: Sendable>(_ options: QueryOptions<T>) async throws -> T {
        let resolved = resolve(options, imperative: true)
        let query = queryCache.build(resolved)
        if let data = query.state.data { return data }
        return try await query.fetch(options: resolved).value
    }

    // MARK: Bulk operations

    /// Marks matching queries invalidated and refetches them by `refetchType` (default `.active`).
    /// Returns when those refetches finish (B27).
    public func invalidateQueries(_ filters: QueryFilters = QueryFilters(), refetchType: RefetchType = .active) async {
        let matching = queryCache.findAll(filters)
        matching.forEach { $0.invalidate() }
        let toRefetch: [any ManagedQuery]
        switch refetchType {
        case .none: return
        case .active: toRefetch = matching.filter { $0.isActive }
        case .inactive: toRefetch = matching.filter { !$0.isActive }
        case .all: toRefetch = matching
        }
        await refetch(toRefetch, cancelRefetch: true)
    }

    /// `invalidateQueries` for a key prefix (or exact key).
    public func invalidateQueries(_ queryKey: QueryKey, exact: Bool = false, refetchType: RefetchType = .active) async {
        await invalidateQueries(QueryFilters(queryKey: queryKey, exact: exact), refetchType: refetchType)
    }

    /// Refetches matching queries without invalidating them (B28). With no `type` it refetches active and
    /// inactive queries, skipping disabled ones and ones without a query function (D24).
    public func refetchQueries(_ filters: QueryFilters = QueryFilters(), cancelRefetch: Bool = true) async {
        await refetch(queryCache.findAll(filters), cancelRefetch: cancelRefetch)
    }

    /// `refetchQueries` for a key prefix (or exact key).
    public func refetchQueries(_ queryKey: QueryKey, exact: Bool = false) async {
        await refetchQueries(QueryFilters(queryKey: queryKey, exact: exact))
    }

    /// Starts the refetches and waits for them, except for paused ones (offline), which return at once.
    private func refetch(_ queries: [any ManagedQuery], cancelRefetch: Bool) async {
        var tasks: [Task<Void, Never>] = []
        for query in queries where !query.isDisabled {
            let task = query.startRefetch(cancelRefetch: cancelRefetch)
            if query.fetchStatus != .paused { tasks.append(task) }
        }
        for task in tasks { await task.value }
    }

    /// Cancels running fetches of matching queries; each returns to its state before the fetch (B16).
    public func cancelQueries(_ filters: QueryFilters = QueryFilters()) async {
        queryCache.findAll(filters).forEach { $0.cancel() }
    }

    /// `cancelQueries` for a key prefix (or exact key).
    public func cancelQueries(_ queryKey: QueryKey, exact: Bool = false) async {
        await cancelQueries(QueryFilters(queryKey: queryKey, exact: exact))
    }

    /// Removes matching queries from the cache (B29). Their observers move to a fresh query.
    public func removeQueries(_ filters: QueryFilters = QueryFilters()) {
        queryCache.findAll(filters).forEach { queryCache.remove($0) }
    }

    /// `removeQueries` for a key prefix (or exact key).
    public func removeQueries(_ queryKey: QueryKey, exact: Bool = false) {
        removeQueries(QueryFilters(queryKey: queryKey, exact: exact))
    }

    /// Puts matching queries back to their initial state and refetches the active ones (B30).
    public func resetQueries(_ filters: QueryFilters = QueryFilters()) async {
        let matching = queryCache.findAll(filters)
        matching.forEach { $0.reset() }
        await refetch(matching.filter { $0.isActive }, cancelRefetch: true)
    }

    /// `resetQueries` for a key prefix (or exact key).
    public func resetQueries(_ queryKey: QueryKey, exact: Bool = false) async {
        await resetQueries(QueryFilters(queryKey: queryKey, exact: exact))
    }

    /// Number of matching queries that are fetching. Observable from SwiftUI (B32).
    public func isFetching(_ filters: QueryFilters = QueryFilters()) -> Int {
        queryCache.findAll(filters).filter { $0.fetchStatus == .fetching }.count
    }

    /// Number of matching mutations that are pending. Observable from SwiftUI (B32).
    public func isMutating(_ filters: MutationFilters = MutationFilters()) -> Int {
        mutationCache.findAll(filters).filter { $0.status == .pending }.count
    }

    /// Runs paused mutations now and returns when they settle (B43). Offline it does nothing: they stay
    /// paused and run on reconnect (D33).
    public func resumePausedMutations() async {
        guard onlineManager.isOnline else { return }
        await mutationCache.resumePaused()
    }

    /// Removes every query and mutation.
    public func clear() {
        queryCache.clear()
        mutationCache.clear()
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
        _ options: QueryOptions<T>, select: @escaping @Sendable (T) -> S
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
