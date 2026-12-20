import Foundation

// W5-01 … W5-03: dehydrate a client's cache into a `DehydratedState` and hydrate it back.

/// Whether a query is a plain or an infinite query (an infinite query's data is `InfiniteData`).
public enum QueryType: String, Sendable, Hashable, Codable {
    /// A plain query.
    case query
    /// An infinite (paged) query.
    case infinite
}

/// A query state with its data type erased (what `dehydrate` stores).
public typealias AnyQueryState = QueryState<any Sendable>

/// One dehydrated query.
public struct DehydratedQuery: Sendable {
    /// The key.
    public var queryKey: QueryKey
    /// The cache identity of the key (W2-14).
    public var queryHash: String
    /// The state, with `data` passed through `serializeData`.
    public var state: AnyQueryState
    /// The query's `meta`, if any.
    public var meta: QueryMeta?
    /// `.infinite` when the data is `InfiniteData` (so it stays infinite when hydrated).
    public var queryType: QueryType
    /// Clock time (ms) of the dehydration.
    public var dehydratedAt: Int64

    /// Creates a dehydrated query.
    public init(
        queryKey: QueryKey, queryHash: String? = nil, state: AnyQueryState, meta: QueryMeta? = nil,
        queryType: QueryType = .query, dehydratedAt: Int64 = 0
    ) {
        self.queryKey = queryKey
        self.queryHash = queryHash ?? queryKey.hash
        self.state = state
        self.meta = meta
        self.queryType = queryType
        self.dehydratedAt = dehydratedAt
    }
}

/// One dehydrated mutation.
public struct DehydratedMutation: Sendable {
    /// The mutation key, if any (`setMutationDefaults` gives the function on hydration).
    public var mutationKey: QueryKey?
    /// The state (variables, context, data, status, `isPaused`, …).
    public var state: AnyMutationState
    /// The mutation's `meta`, if any.
    public var meta: QueryMeta?
    /// The scope id, if any.
    public var scope: String?

    /// Creates a dehydrated mutation.
    public init(mutationKey: QueryKey? = nil, state: AnyMutationState, meta: QueryMeta? = nil, scope: String? = nil) {
        self.mutationKey = mutationKey
        self.state = state
        self.meta = meta
        self.scope = scope
    }
}

/// A snapshot of a client's cache (W5-01): plain values, ready to be encoded by a `DehydratedStateCodec`.
public struct DehydratedState: Sendable {
    /// The dehydrated queries, oldest first.
    public var queries: [DehydratedQuery]
    /// The dehydrated mutations, oldest first.
    public var mutations: [DehydratedMutation]

    /// Creates a state; both lists may be empty.
    public init(queries: [DehydratedQuery] = [], mutations: [DehydratedMutation] = []) {
        self.queries = queries
        self.mutations = mutations
    }
}

/// Options for `dehydrate` (W5-01). `nil` = the client's `defaultOptions.dehydrate`, then the built-in default.
public struct DehydrateOptions: Sendable {
    /// Which queries to include. Default: `success` queries only.
    public var shouldDehydrateQuery: (@MainActor @Sendable (any AnyQuery) -> Bool)?
    /// Which mutations to include. Default: paused mutations only.
    public var shouldDehydrateMutation: (@MainActor @Sendable (any AnyMutation) -> Bool)?
    /// Turns each query's data into a storable value (e.g. a `Date` into a string). Default: unchanged.
    public var serializeData: (@Sendable (any Sendable) -> any Sendable)?

    /// Creates dehydrate options.
    public init(
        shouldDehydrateQuery: (@MainActor @Sendable (any AnyQuery) -> Bool)? = nil,
        shouldDehydrateMutation: (@MainActor @Sendable (any AnyMutation) -> Bool)? = nil,
        serializeData: (@Sendable (any Sendable) -> any Sendable)? = nil
    ) {
        self.shouldDehydrateQuery = shouldDehydrateQuery
        self.shouldDehydrateMutation = shouldDehydrateMutation
        self.serializeData = serializeData
    }

    /// The built-in query filter: `status == .success`.
    @MainActor
    public static func defaultShouldDehydrateQuery(_ query: any AnyQuery) -> Bool { query.status == .success }

    /// The built-in mutation filter: `isPaused`.
    @MainActor
    public static func defaultShouldDehydrateMutation(_ mutation: any AnyMutation) -> Bool { mutation.isPaused }
}

/// Options for `hydrate` (W5-02). `nil` = the client's `defaultOptions.hydrate`.
public struct HydrateOptions: Sendable {
    /// Defaults for the hydrated queries (they win over the client's query defaults).
    public var queries: QueryDefaults?
    /// Defaults for the hydrated mutations (they win over the client's mutation defaults).
    public var mutations: MutationDefaults?
    /// Turns stored data back into the app's value (the reverse of `serializeData`). Default: unchanged.
    public var deserializeData: (@Sendable (any Sendable) -> any Sendable)?

    /// Creates hydrate options.
    public init(
        queries: QueryDefaults? = nil,
        mutations: MutationDefaults? = nil,
        deserializeData: (@Sendable (any Sendable) -> any Sendable)? = nil
    ) {
        self.queries = queries
        self.mutations = mutations
        self.deserializeData = deserializeData
    }
}

/// Lets `InfiniteData` be recognised without knowing its page and param types.
protocol InfiniteDataMarker {}
extension InfiniteData: InfiniteDataMarker {}

/// Internal: what dehydration and hydration need from a typed query.
@MainActor
protocol HydratableQuery: ManagedQuery {
    var queryType: QueryType { get }
    var anyState: AnyQueryState { get }
    var hydrationDefaults: QueryDefaults? { get }
    var clockNow: Int64 { get }
    /// Writes a newer hydrated state; false when the data does not have this query's type.
    func hydrateAny(_ state: AnyQueryState) -> Bool
}

extension CachedQuery: HydratableQuery {
    /// `.infinite` when the data type is `InfiniteData`.
    public var queryType: QueryType { T.self is any InfiniteDataMarker.Type ? .infinite : .query }

    /// The state with its data type erased.
    public var anyState: AnyQueryState { state.erased() }

    var clockNow: Int64 { cache?.clock.now() ?? 0 }

    func hydrateAny(_ hydrated: AnyQueryState) -> Bool {
        guard let typed = hydrated.typed(as: T.self) else { return false }
        hydrate(typed)
        return true
    }
}

extension AnyQuery {
    /// `.infinite` for an infinite query (W5-02).
    public var queryType: QueryType { (self as? any HydratableQuery)?.queryType ?? .query }
}

extension QueryState {
    /// This state with the data type erased.
    func erased() -> AnyQueryState {
        var s = AnyQueryState()
        s.data = data.map { $0 as any Sendable }
        s.dataUpdatedAt = dataUpdatedAt
        s.error = error
        s.errorUpdatedAt = errorUpdatedAt
        s.failureCount = failureCount
        s.failureReason = failureReason
        s.status = status
        s.fetchStatus = fetchStatus
        s.isInvalidated = isInvalidated
        s.fetchDirection = fetchDirection
        s.dataUpdateCount = dataUpdateCount
        s.errorUpdateCount = errorUpdateCount
        return s
    }

    /// This state with data of type `U`; nil when there is data of another type.
    func typed<U: Sendable>(as type: U.Type) -> QueryState<U>? {
        var s = QueryState<U>()
        if let data {
            guard let value = data as? U else { return nil }
            s.data = value
        }
        s.dataUpdatedAt = dataUpdatedAt
        s.error = error
        s.errorUpdatedAt = errorUpdatedAt
        s.failureCount = failureCount
        s.failureReason = failureReason
        s.status = status
        s.fetchStatus = fetchStatus
        s.isInvalidated = isInvalidated
        s.fetchDirection = fetchDirection
        s.dataUpdateCount = dataUpdateCount
        s.errorUpdateCount = errorUpdateCount
        return s
    }
}

extension QueryOptions {
    /// These options with every unset field taken from `defaults` (used for hydrated queries).
    func filling(from defaults: QueryDefaults) -> QueryOptions<T> {
        let erase: @MainActor @Sendable (CachedQuery<T>) -> any AnyQuery = { $0 }
        var merged = self
        merged.enabled = enabled ?? defaults.enabled?.map(erase)
        merged.staleTime = staleTime ?? defaults.staleTime?.map(erase)
        merged.gcTime = gcTime ?? defaults.gcTime
        merged.retry = retry ?? defaults.retry
        merged.retryDelay = retryDelay ?? defaults.retryDelay
        merged.refetchOnMount = refetchOnMount ?? defaults.refetchOnMount?.map(erase)
        merged.refetchOnFocus = refetchOnFocus ?? defaults.refetchOnFocus?.map(erase)
        merged.refetchOnReconnect = refetchOnReconnect ?? defaults.refetchOnReconnect?.map(erase)
        merged.refetchInterval = refetchInterval ?? defaults.refetchInterval?.map(erase)
        merged.networkMode = networkMode ?? defaults.networkMode
        merged.cancelOnUnsubscribe = cancelOnUnsubscribe ?? defaults.cancelOnUnsubscribe
        merged.refetchIntervalInBackground = refetchIntervalInBackground ?? defaults.refetchIntervalInBackground
        merged.retryOnMount = retryOnMount ?? defaults.retryOnMount
        merged.throwOnError = throwOnError ?? defaults.throwOnError?.map(erase)
        merged.meta = meta ?? defaults.meta
        merged.notifyOnChangeProps = notifyOnChangeProps ?? defaults.notifyOnChangeProps
        merged.persister = persister ?? defaults.persister.map { typedPersister($0) }
        if merged.queryFn == nil, let anyFn = defaults.queryFn {
            merged.queryFn = { context in
                let value = try await anyFn(context)
                guard let typed = value as? T else {
                    throw QueryError.typeMismatch(expected: "\(T.self)", actual: "\(type(of: value))")
                }
                return typed
            }
        }
        return merged
    }
}

extension MutationDefaults {
    /// Mutation options for a hydrated mutation: key, scope, meta, and these defaults (W5-03).
    func hydratedOptions(
        mutationKey: QueryKey?, scope: String?, meta: QueryMeta?
    ) -> MutationOptions<any Sendable, any Sendable, any Sendable> {
        var options = MutationOptions<any Sendable, any Sendable, any Sendable>(
            mutationKey: mutationKey, retry: retry, retryDelay: retryDelay, networkMode: networkMode,
            scope: scope, gcTime: gcTime, meta: meta ?? self.meta
        )
        options.mutationFn = mutationFn
        return options
    }
}

extension QueryCache {
    /// W5-02: re-types a hydrated query (not yet built with a data type, no observers) as `CachedQuery<T>`.
    /// `requireData`: only when its data has type `T` (a read); otherwise data of another type is dropped.
    /// Returns nil when `existing` is not such a query (or already has type `T`).
    func adoptHydrated<T: Sendable>(
        _ existing: any ManagedQuery, options: ResolvedQueryOptions<T>, requireData: Bool
    ) -> CachedQuery<T>? {
        if let typed = existing as? CachedQuery<T> {
            if !requireData { typed.hydrationDefaults = nil }
            return nil
        }
        guard let hydrated = existing as? any HydratableQuery, let defaults = hydrated.hydrationDefaults,
              existing.observerCount == 0 else { return nil }
        let state = hydrated.anyState.typed(as: T.self)
        if requireData, state?.data == nil { return nil }
        var resolved = options
        if requireData {
            // A read keeps the hydrated options; a build uses the caller's.
            guard let client else { return nil }
            resolved = client.resolve(
                QueryOptions<T>(queryKey: existing.queryKey, meta: existing.meta).filling(from: defaults)
            )
            resolved.queryHash = existing.queryHash
        }
        var initial = state ?? CachedQuery<T>.initialState(options: resolved, now: clock.now())
        initial.fetchStatus = .idle
        let query = CachedQuery(
            options: resolved, clock: clock, focusManager: focusManager, onlineManager: onlineManager, cache: self,
            state: initial
        )
        query.hydrationDefaults = requireData ? defaults : nil
        existing.destroy()
        replace(query)
        query.scheduleGc()
        return query
    }
}

// MARK: dehydrate

/// W5-01: the state of one query (TanStack `dehydrateQuery`), with `serializeData` applied to its data.
/// Nil for a query that is not one of this library's queries.
@MainActor
public func dehydrateQuery(
    _ query: any AnyQuery, serializeData: (@Sendable (any Sendable) -> any Sendable)? = nil
) -> DehydratedQuery? {
    guard let hydratable = query as? any HydratableQuery else { return nil }
    var state = hydratable.anyState
    if let serializeData, let data = state.data { state.data = serializeData(data) }
    return DehydratedQuery(
        queryKey: query.queryKey, queryHash: query.queryHash, state: state, meta: query.meta,
        queryType: hydratable.queryType, dehydratedAt: hydratable.clockNow
    )
}

/// W5-01: the state of one mutation.
@MainActor
public func dehydrateMutation(_ mutation: any AnyMutation) -> DehydratedMutation {
    DehydratedMutation(
        mutationKey: mutation.mutationKey, state: mutation.anyState, meta: mutation.meta, scope: mutation.scope
    )
}

/// W5-01: a snapshot of `client`'s cache. By default only `success` queries and paused mutations are included.
/// `options` win over the client's `defaultOptions.dehydrate`.
@MainActor
public func dehydrate(_ client: QueryClient, options: DehydrateOptions = DehydrateOptions()) -> DehydratedState {
    let defaults = client.defaultOptions.dehydrate
    let shouldDehydrateQuery = options.shouldDehydrateQuery ?? defaults.shouldDehydrateQuery
        ?? DehydrateOptions.defaultShouldDehydrateQuery
    let shouldDehydrateMutation = options.shouldDehydrateMutation ?? defaults.shouldDehydrateMutation
        ?? DehydrateOptions.defaultShouldDehydrateMutation
    let serializeData = options.serializeData ?? defaults.serializeData
    let now = client.clock.now()
    let queries = client.queryCache.getAll().filter(shouldDehydrateQuery).compactMap { query -> DehydratedQuery? in
        guard var dehydrated = dehydrateQuery(query, serializeData: serializeData) else { return nil }
        dehydrated.dehydratedAt = now
        return dehydrated
    }
    let mutations = client.mutationCache.getAll().filter(shouldDehydrateMutation).map(dehydrateMutation)
    return DehydratedState(queries: queries, mutations: mutations)
}

// MARK: hydrate

/// W5-02 / W5-03: puts the queries and mutations of `state` into `client`'s cache.
/// - A query already cached keeps its data unless the hydrated data is newer (`dataUpdatedAt`); its running
///   fetch is kept. A new query is created `idle` (a running fetch is not restored), typed by its data.
/// - An infinite query stays infinite: a refetch reloads all its pages.
/// - Mutations are added with their state; paused ones run on `resumePausedMutations()` (or reconnect) with the
///   function from `setMutationDefaults` for their key.
/// `options` win over the client's `defaultOptions.hydrate`.
@MainActor
public func hydrate(_ client: QueryClient, _ state: DehydratedState, options: HydrateOptions = HydrateOptions()) {
    let defaults = client.defaultOptions.hydrate
    let deserializeData = options.deserializeData ?? defaults.deserializeData
    let queryDefaults = (defaults.queries ?? QueryDefaults()).merging(options.queries ?? QueryDefaults())
    let mutationDefaults = (defaults.mutations ?? MutationDefaults()).merging(options.mutations ?? MutationDefaults())

    client.notifyManager.batch {
        for dehydrated in state.mutations {
            let mutationOptions = mutationDefaults.hydratedOptions(
                mutationKey: dehydrated.mutationKey, scope: dehydrated.scope, meta: dehydrated.meta
            )
            _ = client.mutationCache.build(mutationOptions, state: dehydrated.state)
        }

        for dehydrated in state.queries {
            var hydratedState = dehydrated.state
            if let deserializeData, let data = hydratedState.data { hydratedState.data = deserializeData(data) }
            if let existing = client.queryCache.find(queryHash: dehydrated.queryHash) as? any HydratableQuery {
                if existing.dataUpdatedAt < hydratedState.dataUpdatedAt {
                    _ = existing.hydrateAny(hydratedState)
                }
                continue
            }
            hydratedState.fetchStatus = .idle
            if hydratedState.data != nil { hydratedState.status = .success }
            let build = HydratedQueryBuilder(
                client: client, key: dehydrated.queryKey, hash: dehydrated.queryHash, meta: dehydrated.meta,
                defaults: queryDefaults
            )
            if let data = hydratedState.data {
                build.open(data, state: hydratedState)
            } else {
                build.make(as: (any Sendable).self, state: hydratedState)
            }
        }
    }
}

/// Creates hydrated queries typed by their data (the existential data opens to its runtime type).
@MainActor
private struct HydratedQueryBuilder {
    let client: QueryClient
    let key: QueryKey
    let hash: String
    let meta: QueryMeta?
    let defaults: QueryDefaults

    /// Called with an existential, so `T` is the data's runtime type.
    func open<T: Sendable>(_ sample: T, state: AnyQueryState) {
        make(as: T.self, state: state)
    }

    func make<T: Sendable>(as type: T.Type, state: AnyQueryState) {
        guard let typed = state.typed(as: T.self) else { return }
        var resolved = client.resolve(QueryOptions<T>(queryKey: key, meta: meta).filling(from: defaults))
        resolved.queryHash = hash
        let query = client.queryCache.build(resolved, state: typed)
        query.hydrationDefaults = defaults
    }
}
