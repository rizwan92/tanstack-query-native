import Foundation
import Observation

/// Which queries a filter matches by observer state.
public enum QueryTypeFilter: Sendable, Hashable {
    /// Queries with at least one observer.
    case active
    /// Queries with no observer.
    case inactive
    /// Every query.
    case all
}

/// Selects queries. All given conditions must hold.
public struct QueryFilters: Sendable {
    /// Key prefix (or the exact key with `exact`). `nil` = every key.
    public var queryKey: QueryKey?
    /// Match only the equal key. `nil` = not set: `find` matches exactly, everything else by prefix.
    public var exact: Bool?
    /// Observer state. `nil` = every query.
    public var type: QueryTypeFilter?
    /// Match only stale (`true`) or fresh (`false`) queries.
    public var stale: Bool?
    /// Match only this fetch status.
    public var fetchStatus: FetchStatus?
    /// Your own condition.
    public var predicate: (@MainActor @Sendable (any AnyQuery) -> Bool)?

    /// Creates filters; with no arguments they match every query.
    public init(
        queryKey: QueryKey? = nil,
        exact: Bool? = nil,
        type: QueryTypeFilter? = nil,
        stale: Bool? = nil,
        fetchStatus: FetchStatus? = nil,
        predicate: (@MainActor @Sendable (any AnyQuery) -> Bool)? = nil
    ) {
        self.queryKey = queryKey
        self.exact = exact
        self.type = type
        self.stale = stale
        self.fetchStatus = fetchStatus
        self.predicate = predicate
    }

    /// True when `query` meets every condition (`defaultType` is used when `type` is nil, `defaultExact`
    /// when `exact` is nil).
    @MainActor
    public func matches(_ query: any AnyQuery, defaultType: QueryTypeFilter = .all, defaultExact: Bool = false) -> Bool {
        if let key = queryKey {
            if exact ?? defaultExact ? query.queryKey != key : !query.queryKey.starts(with: key) { return false }
        }
        switch type ?? defaultType {
        case .active: if !query.isActive { return false }
        case .inactive: if query.isActive { return false }
        case .all: break
        }
        if let stale, query.isStale != stale { return false }
        if let fetchStatus, query.fetchStatus != fetchStatus { return false }
        if let predicate, !predicate(query) { return false }
        return true
    }
}

/// All cached queries of a client (W3-01), in the order they were added.
@MainActor
@Observable
public final class QueryCache {
    private var entries: [String: any ManagedQuery] = [:]
    private var order: [String] = []
    @ObservationIgnored private let listeners = ListenerSet<QueryCacheEvent>()
    @ObservationIgnored let clock: any QueryClock
    @ObservationIgnored let focusManager: FocusManager
    @ObservationIgnored let onlineManager: OnlineManager
    @ObservationIgnored let notifyManager: NotifyManager
    @ObservationIgnored weak var client: QueryClient?
    /// Callbacks for every query (W3-03).
    @ObservationIgnored public var config: QueryCacheConfig

    init(
        clock: any QueryClock, focusManager: FocusManager, onlineManager: OnlineManager,
        notifyManager: NotifyManager, config: QueryCacheConfig
    ) {
        self.clock = clock
        self.focusManager = focusManager
        self.onlineManager = onlineManager
        self.notifyManager = notifyManager
        self.config = config
    }

    /// Every cached query, oldest first.
    public var queries: [any AnyQuery] { order.compactMap { entries[$0] } }

    /// Every cached query, oldest first (TanStack `getAll`).
    public func getAll() -> [any AnyQuery] { queries }

    /// The hash of `key` under the client's `queryKeyHashFn` defaults (W2-14).
    func hash(_ key: QueryKey) -> String {
        client?.queryHash(for: key) ?? key.hash
    }

    /// The query with exactly this key (hashed with the matching `queryKeyHashFn` default), if cached.
    public func find(_ key: QueryKey) -> (any AnyQuery)? { entries[hash(key)] }

    /// The first query matching `filters` (W3-01). `exact` defaults to true here, as in TanStack.
    public func find(_ filters: QueryFilters) -> (any AnyQuery)? {
        if let key = filters.queryKey, filters.exact ?? true {
            guard let query = entries[hash(key)], filters.matches(query, defaultExact: true) else { return nil }
            return query
        }
        return managedQueries.first { filters.matches($0, defaultExact: true) }
    }

    /// The query with this hash, if cached (W2-14).
    public func find(queryHash: String) -> (any AnyQuery)? { entries[queryHash] }

    /// The typed query with exactly this key, if cached with data type `T`.
    public func query<T: Sendable>(_ key: QueryKey, as type: T.Type = T.self) -> CachedQuery<T>? {
        let queryHash = hash(key)
        guard let existing = entries[queryHash] else { return nil }
        if let typed = existing as? CachedQuery<T> { return typed }
        guard let client else { return nil }
        var options = client.resolve(QueryOptions<T>(queryKey: key))
        options.queryHash = queryHash
        return adoptHydrated(existing, options: options, requireData: true)
    }

    /// W5-02: puts `replacement` in the place of the query cached under its hash (same position, no events).
    func replace(_ replacement: any ManagedQuery) {
        entries[replacement.queryHash] = replacement
    }

    /// Every query matching `filters` (by key prefix unless `exact`), oldest first (W3-01).
    public func findAll(_ filters: QueryFilters = QueryFilters()) -> [any AnyQuery] {
        findAllManaged(filters)
    }

    /// W3-02: calls `listener` with every cache event. Cancel the returned subscription to stop.
    @discardableResult
    public func subscribe(_ listener: @escaping @MainActor (QueryCacheEvent) -> Void) -> QuerySubscription {
        let id = listeners.add(listener)
        return QuerySubscription { [weak self] in self?.listeners.remove(id) }
    }

    /// Calls `listener` after every cache event (any query added, removed or changed).
    @discardableResult
    public func subscribe(_ listener: @escaping @MainActor () -> Void) -> QuerySubscription {
        subscribe { (_: QueryCacheEvent) in listener() }
    }

    /// Gets the query for `options`, or creates it (W3-01). Options are resolved with the client defaults.
    /// One key must always hold one data type.
    public func build<T: Sendable>(_ options: QueryOptions<T>) -> CachedQuery<T> {
        guard let client else { preconditionFailure("QueryCache used after its QueryClient was released") }
        return build(client.resolve(options))
    }

    func build<T: Sendable>(_ options: ResolvedQueryOptions<T>, state: QueryState<T>? = nil) -> CachedQuery<T> {
        if let existing = entries[options.queryHash] {
            if let adopted: CachedQuery<T> = adoptHydrated(existing, options: options, requireData: false) {
                return adopted
            }
            guard let typed = existing as? CachedQuery<T> else {
                preconditionFailure("Query \(options.queryKey) holds \(Swift.type(of: existing)), not CachedQuery<\(T.self)>. One key must always hold one data type.")
            }
            typed.fillInitialData(from: options)
            return typed
        }
        let query = CachedQuery(
            options: options, clock: clock, focusManager: focusManager, onlineManager: onlineManager, cache: self,
            state: state
        )
        entries[options.queryHash] = query
        order.append(options.queryHash)
        query.scheduleGc()
        notify(QueryCacheEvent(kind: .added, query: query))
        return query
    }

    /// Removes `query` (W3-01): its fetch is cancelled and its observers move to a fresh query.
    /// A query that is no longer the cached instance for its hash is left alone.
    public func remove(_ query: any AnyQuery) {
        guard let managed = query as? any ManagedQuery, let existing = entries[query.queryHash],
              existing === managed else { return }
        entries[query.queryHash] = nil
        order.removeAll { $0 == query.queryHash }
        notify(QueryCacheEvent(kind: .removed, query: managed))
        managed.destroy()
    }

    /// Removes every query (W3-01).
    public func clear() {
        notifyManager.batch {
            for query in managedQueries { remove(query) }
        }
    }

    var managedQueries: [any ManagedQuery] { order.compactMap { entries[$0] } }

    func findAllManaged(_ filters: QueryFilters, defaultType: QueryTypeFilter = .all) -> [any ManagedQuery] {
        managedQueries.filter { filters.matches($0, defaultType: defaultType) }
    }

    /// Sends `event` to every listener through the notify manager (W3-12).
    func notify(_ event: QueryCacheEvent) {
        notifyManager.batch {
            for listener in listeners.functions {
                notifyManager.schedule { listener(event) }
            }
        }
    }

    func onFocus() {
        for query in managedQueries { query.onFocus() }
    }

    func onOnline() {
        for query in managedQueries { query.onOnline() }
    }
}
