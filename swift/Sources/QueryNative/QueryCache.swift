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
    /// Match only the equal key.
    public var exact: Bool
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
        exact: Bool = false,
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

    /// True when `query` meets every condition (`defaultType` is used when `type` is nil).
    @MainActor
    public func matches(_ query: any AnyQuery, defaultType: QueryTypeFilter = .all) -> Bool {
        if let key = queryKey {
            if exact ? query.queryKey != key : !query.queryKey.starts(with: key) { return false }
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

/// All cached queries of a client.
@MainActor
@Observable
public final class QueryCache {
    private var entries: [String: any ManagedQuery] = [:]
    @ObservationIgnored private let listeners = ListenerSet<Void>()
    @ObservationIgnored let clock: any QueryClock
    @ObservationIgnored let focusManager: FocusManager
    @ObservationIgnored let onlineManager: OnlineManager
    @ObservationIgnored weak var client: QueryClient?

    init(clock: any QueryClock, focusManager: FocusManager, onlineManager: OnlineManager) {
        self.clock = clock
        self.focusManager = focusManager
        self.onlineManager = onlineManager
    }

    /// Every cached query.
    public var queries: [any AnyQuery] { Array(entries.values) }

    /// The hash of `key` under the client's `queryKeyHashFn` defaults (W2-14).
    func hash(_ key: QueryKey) -> String {
        client?.queryHash(for: key) ?? key.hash
    }

    /// The query with exactly this key (hashed with the matching `queryKeyHashFn` default), if cached.
    public func find(_ key: QueryKey) -> (any AnyQuery)? { entries[hash(key)] }

    /// The query with this hash, if cached (W2-14).
    public func find(queryHash: String) -> (any AnyQuery)? { entries[queryHash] }

    /// The typed query with exactly this key, if cached with data type `T`.
    public func query<T: Sendable>(_ key: QueryKey, as type: T.Type = T.self) -> CachedQuery<T>? {
        entries[hash(key)] as? CachedQuery<T>
    }

    /// Calls `listener` after any query is added, removed or changed.
    public func subscribe(_ listener: @escaping @MainActor () -> Void) -> QuerySubscription {
        let id = listeners.add { _ in listener() }
        return QuerySubscription { [weak self] in self?.listeners.remove(id) }
    }

    func build<T: Sendable>(_ options: ResolvedQueryOptions<T>) -> CachedQuery<T> {
        if let existing = entries[options.queryHash] {
            guard let typed = existing as? CachedQuery<T> else {
                preconditionFailure("Query \(options.queryKey) holds \(Swift.type(of: existing)), not CachedQuery<\(T.self)>. One key must always hold one data type.")
            }
            typed.fillInitialData(from: options)
            return typed
        }
        let query = CachedQuery(
            options: options, clock: clock, focusManager: focusManager, onlineManager: onlineManager, cache: self
        )
        entries[options.queryHash] = query
        query.scheduleGc()
        notify()
        return query
    }

    func remove(_ query: any ManagedQuery) {
        guard let existing = entries[query.queryHash], existing === query else { return }
        entries[query.queryHash] = nil
        notify()
        query.destroy()
    }

    func findAll(_ filters: QueryFilters, defaultType: QueryTypeFilter = .all) -> [any ManagedQuery] {
        entries.values.filter { filters.matches($0, defaultType: defaultType) }
    }

    func notify() {
        listeners.emit(())
    }

    func onFocus() {
        for query in Array(entries.values) { query.onFocus() }
    }

    func onOnline() {
        for query in Array(entries.values) { query.onOnline() }
    }

    func clear() {
        for query in Array(entries.values) { remove(query) }
    }
}
