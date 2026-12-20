import Foundation

/// How often a failed function is retried.
public enum RetryPolicy: Sendable, ExpressibleByIntegerLiteral {
    /// Retry up to this many times (0 = no retry).
    case count(Int)
    /// Retry while the predicate returns true. `failureCount` = failures before this one (0 on the first failure).
    case predicate(@Sendable (_ failureCount: Int, _ error: any Error) -> Bool)

    /// No retry.
    public static let never = RetryPolicy.count(0)
    /// Retry forever (TanStack `retry: true`, W2-09).
    public static let always = RetryPolicy.predicate { _, _ in true }

    /// Creates `.count(value)` from an integer literal.
    public init(integerLiteral value: Int) { self = .count(value) }

    /// `failureCount` = failures before this one (0 on the first failure).
    func shouldRetry(failureCount: Int, error: any Error) -> Bool {
        switch self {
        case .count(let max): failureCount < max
        case .predicate(let predicate): predicate(failureCount, error)
        }
    }
}

/// The wait before a retry.
public enum RetryDelay: Sendable, ExpressibleByIntegerLiteral {
    /// `min(1000 * 2^attempt, 30000)` ms, `attempt` 0-based. The default.
    case exponential
    /// The same delay before every retry.
    case fixed(QueryDuration)
    /// Your own delay for retry `attempt` (0-based).
    case custom(@Sendable (_ attempt: Int, _ error: any Error) -> QueryDuration)

    /// Creates `.fixed` from milliseconds.
    public init(integerLiteral value: Int64) { self = .fixed(.milliseconds(value)) }

    /// W2-15: a negative delay is a programmer error.
    func milliseconds(attempt: Int, error: any Error) -> Int64 {
        switch self {
        case .exponential:
            let exp = min(attempt, 30)
            return min(1000 * (Int64(1) << Int64(exp)), 30_000)
        case .fixed(let duration):
            return duration.validated("retryDelay").milliseconds ?? Int64.max / 2
        case .custom(let fn):
            return fn(attempt, error).validated("retryDelay").milliseconds ?? Int64.max / 2
        }
    }

    func validate() {
        if case .fixed(let duration) = self { _ = duration.validated("retryDelay") }
    }
}

/// When a trigger (mount, focus, reconnect) refetches a query.
public enum RefetchTrigger: Sendable, Hashable, ExpressibleByBooleanLiteral {
    /// Never refetch on this trigger.
    case never
    /// Refetch only when the data is stale (`true`). The default.
    case ifStale
    /// Always refetch.
    case always

    /// `true` = `.ifStale`, `false` = `.never`.
    public init(booleanLiteral value: Bool) { self = value ? .ifStale : .never }
}

/// How fetches react to the network state.
public enum NetworkMode: Sendable, Hashable {
    /// Offline: fetches pause and continue on reconnect. The default.
    case online
    /// Ignore the network state (retries still wait while the app is unfocused, W2-08).
    case always
    /// The first attempt runs even offline; retries pause until the network is back (W2-07).
    case offlineFirst
}

/// The direction of an infinite-query page fetch.
public enum FetchDirection: Sendable, Hashable {
    /// `fetchNextPage()`.
    case forward
    /// `fetchPreviousPage()`.
    case backward
}

/// Free-form data attached to a query or a mutation (W2-06), e.g. `["errorMessage": "Could not load"]`.
public typealias QueryMeta = [String: any Sendable]

/// Pass as `queryFn: .skip` to turn a query off (TanStack `skipToken`, W2-03).
public enum SkipToken: Sendable {
    /// The query never fetches by itself, nor on invalidate, reset or bulk refetch.
    case skip
}

/// What a query function receives.
public struct QueryFunctionContext: Sendable {
    /// The key of the query being fetched.
    public let queryKey: QueryKey
    /// The client that runs the fetch.
    public let client: QueryClient
    /// The query's `meta`.
    public let meta: QueryMeta?
    /// The cache hash of the query being fetched, from its own `queryKeyHashFn` (or the defaults'). Find the
    /// query with `client.queryCache.find(queryHash:)`.
    public let queryHash: String

    /// Creates a context for the query cached under `queryHash`.
    public init(queryKey: QueryKey, client: QueryClient, meta: QueryMeta? = nil, queryHash: String) {
        self.queryKey = queryKey
        self.client = client
        self.meta = meta
        self.queryHash = queryHash
    }

    /// Creates a context; the hash is the client's hash of `queryKey` (its `queryKeyHashFn` defaults).
    @MainActor
    public init(queryKey: QueryKey, client: QueryClient, meta: QueryMeta? = nil) {
        self.init(queryKey: queryKey, client: client, meta: meta, queryHash: client.queryHash(for: queryKey))
    }
}

/// A `staleTime` value (W2-01): a duration, or `static` (never stale, even after invalidation).
public enum StaleTime: Sendable, Hashable, ExpressibleByIntegerLiteral {
    /// Data younger than this is fresh. `.infinite` = stale only by invalidation.
    case duration(QueryDuration)
    /// Never stale while the query has data, even after `invalidateQueries`; bulk refetches skip it.
    case `static`

    /// Creates `.duration` from milliseconds.
    public init(integerLiteral value: Int64) { self = .duration(.milliseconds(value)) }

    /// Zero: stale at once. The default.
    public static let zero = StaleTime.duration(.zero)
    /// Stale only by invalidation.
    public static let infinite = StaleTime.duration(.infinite)
    /// A duration in milliseconds.
    public static func milliseconds(_ value: Int64) -> StaleTime { .duration(.milliseconds(value)) }
    /// A duration in seconds.
    public static func seconds(_ value: Double) -> StaleTime { .duration(.seconds(value)) }
    /// A duration in minutes.
    public static func minutes(_ value: Double) -> StaleTime { .duration(.minutes(value)) }

    func validated() -> StaleTime {
        if case .duration(let duration) = self { _ = duration.validated("staleTime") }
        return self
    }
}

/// An option given as a value or as a function of the query, evaluated each time the option is checked (W2-02).
/// `Query` is `CachedQuery<T>` in `QueryOptions<T>` and `any AnyQuery` in `QueryDefaults`.
public enum QueryOptionValue<Value: Sendable, Query>: Sendable {
    /// A fixed value.
    case value(Value)
    /// Computed from the query every time the option is read.
    case function(@MainActor @Sendable (Query) -> Value)

    /// The value for `query`.
    @MainActor
    public func resolve(_ query: Query) -> Value {
        switch self {
        case .value(let value): value
        case .function(let fn): fn(query)
        }
    }

    /// The fixed value, or nil for a function.
    public var fixedValue: Value? {
        if case .value(let value) = self { return value }
        return nil
    }

    func map<Other>(_ transform: @escaping @MainActor @Sendable (Other) -> Query) -> QueryOptionValue<Value, Other> {
        switch self {
        case .value(let value): .value(value)
        case .function(let fn): .function { fn(transform($0)) }
        }
    }
}

extension QueryOptionValue: ExpressibleByBooleanLiteral
where Value: ExpressibleByBooleanLiteral, Value.BooleanLiteralType == Bool {
    /// A fixed value from a boolean literal (`enabled: false`, `refetchOnMount: true`).
    public init(booleanLiteral value: Bool) { self = .value(Value(booleanLiteral: value)) }
}

extension QueryOptionValue: ExpressibleByIntegerLiteral where Value: ExpressibleByIntegerLiteral {
    /// A fixed value from an integer literal (milliseconds for durations).
    public init(integerLiteral value: Value.IntegerLiteralType) { self = .value(Value(integerLiteral: value)) }
}

extension QueryOptionValue where Value == RefetchTrigger {
    /// Never refetch on this trigger.
    public static var never: Self { .value(.never) }
    /// Refetch when stale.
    public static var ifStale: Self { .value(.ifStale) }
    /// Always refetch (unless `staleTime` is `.static`).
    public static var always: Self { .value(.always) }
}

extension QueryOptionValue where Value == StaleTime {
    /// Never stale while the query has data (W2-01).
    public static var `static`: Self { .value(.static) }
    /// Stale at once.
    public static var zero: Self { .value(.zero) }
    /// Stale only by invalidation.
    public static var infinite: Self { .value(.infinite) }
    /// A duration in milliseconds.
    public static func milliseconds(_ value: Int64) -> Self { .value(.milliseconds(value)) }
    /// A duration in seconds.
    public static func seconds(_ value: Double) -> Self { .value(.seconds(value)) }
    /// A duration in minutes.
    public static func minutes(_ value: Double) -> Self { .value(.minutes(value)) }
}

extension QueryOptionValue where Value == QueryDuration {
    /// Zero (off for `refetchInterval`).
    public static var zero: Self { .value(.zero) }
    /// Infinite (off for `refetchInterval`).
    public static var infinite: Self { .value(.infinite) }
    /// A duration in milliseconds.
    public static func milliseconds(_ value: Int64) -> Self { .value(.milliseconds(value)) }
    /// A duration in seconds.
    public static func seconds(_ value: Double) -> Self { .value(.seconds(value)) }
    /// A duration in minutes.
    public static func minutes(_ value: Double) -> Self { .value(.minutes(value)) }
}

/// A value given directly or produced by a function that runs once, when it is used (`initialData`,
/// `initialDataUpdatedAt`, W2-02).
public enum InitialValue<Value: Sendable>: Sendable {
    /// A fixed value.
    case value(Value)
    /// Called when the value is needed; nil = none.
    case function(@MainActor @Sendable () -> Value?)

    @MainActor
    func resolve() -> Value? {
        switch self {
        case .value(let value): value
        case .function(let fn): fn()
        }
    }
}

extension InitialValue: ExpressibleByIntegerLiteral where Value: ExpressibleByIntegerLiteral {
    /// A fixed value from an integer literal.
    public init(integerLiteral value: Value.IntegerLiteralType) { self = .value(Value(integerLiteral: value)) }
}

extension InitialValue: ExpressibleByFloatLiteral where Value: ExpressibleByFloatLiteral {
    /// A fixed value from a float literal.
    public init(floatLiteral value: Value.FloatLiteralType) { self = .value(Value(floatLiteral: value)) }
}

extension InitialValue: ExpressibleByBooleanLiteral
where Value: ExpressibleByBooleanLiteral, Value.BooleanLiteralType == Bool {
    /// A fixed value from a boolean literal.
    public init(booleanLiteral value: Bool) { self = .value(Value(booleanLiteral: value)) }
}

extension InitialValue: ExpressibleByUnicodeScalarLiteral, ExpressibleByExtendedGraphemeClusterLiteral,
    ExpressibleByStringLiteral where Value == String {
    /// A fixed value from a string literal.
    public init(stringLiteral value: String) { self = .value(value) }
}

/// Data shown while a query is pending, never written to the cache.
public enum PlaceholderData<T: Sendable>: Sendable {
    /// A fixed placeholder.
    case value(T)
    /// Computed from this observer's previous data and previous query (W2-12): keep previous data while the
    /// key changes. `previousQuery` is the query the observer watched before (nil on the first key).
    case function(@MainActor @Sendable (_ previousData: T?, _ previousQuery: CachedQuery<T>?) -> T?)

    /// Keeps showing the observer's previous data while the new key loads.
    public static var keepPreviousData: PlaceholderData<T> { .function { data, _ in data } }

    @MainActor
    func resolve(previous: T?, previousQuery: CachedQuery<T>?) -> T? {
        switch self {
        case .value(let value): value
        case .function(let fn): fn(previous, previousQuery)
        }
    }
}

/// Whether an error is thrown to the imperative caller (W2-05): a value, or a function of the error and query.
public enum ThrowOnError<Query>: Sendable, ExpressibleByBooleanLiteral {
    /// A fixed answer.
    case value(Bool)
    /// Decided per error.
    case function(@MainActor @Sendable (_ error: any Error, _ query: Query) -> Bool)

    /// A fixed answer from a boolean literal.
    public init(booleanLiteral value: Bool) { self = .value(value) }

    /// True when `error` should be thrown.
    @MainActor
    public func shouldThrow(_ error: any Error, _ query: Query) -> Bool {
        switch self {
        case .value(let value): value
        case .function(let fn): fn(error, query)
        }
    }

    func map<Other>(_ transform: @escaping @MainActor @Sendable (Other) -> Query) -> ThrowOnError<Other> {
        switch self {
        case .value(let value): .value(value)
        case .function(let fn): .function { error, query in fn(error, transform(query)) }
        }
    }
}

/// How new data replaces old data (W2-13).
public enum StructuralSharing<T>: Sendable, ExpressibleByBooleanLiteral {
    /// When the new data equals the old data (`==` on `Equatable` data), the old instance is kept. The default.
    case enabled
    /// Always keep the new instance.
    case disabled
    /// Your own merge of the old and new data; throwing during a fetch fails the fetch.
    case custom(@Sendable (_ oldData: T?, _ newData: T) throws -> T)

    /// `true` = `.enabled`, `false` = `.disabled`.
    public init(booleanLiteral value: Bool) { self = value ? .enabled : .disabled }

    /// The data to store, and whether it is the old instance (kept).
    func apply(old: T?, new: T) throws -> (data: T, kept: Bool) {
        switch self {
        case .enabled:
            if let old, dynamicEquals(old, new) { return (old, true) }
            return (new, false)
        case .disabled:
            return (new, false)
        case .custom(let fn):
            let merged = try fn(old, new)
            guard let old, type(of: merged) is AnyObject.Type else { return (merged, false) }
            return (merged, (merged as AnyObject) === (old as AnyObject))
        }
    }
}

/// Untyped query options used as defaults (client-wide or by key prefix). `nil` = not set.
/// Function forms receive the query as `any AnyQuery`.
public struct QueryDefaults: Sendable {
    /// A default query function; its result must have the query's data type.
    public var queryFn: (@Sendable (QueryFunctionContext) async throws -> any Sendable)?
    /// See `QueryOptions.enabled`.
    public var enabled: QueryOptionValue<Bool, any AnyQuery>?
    /// See `QueryOptions.staleTime`.
    public var staleTime: QueryOptionValue<StaleTime, any AnyQuery>?
    /// See `QueryOptions.gcTime`.
    public var gcTime: QueryDuration?
    /// See `QueryOptions.retry`.
    public var retry: RetryPolicy?
    /// See `QueryOptions.retryDelay`.
    public var retryDelay: RetryDelay?
    /// See `QueryOptions.refetchOnMount`.
    public var refetchOnMount: QueryOptionValue<RefetchTrigger, any AnyQuery>?
    /// See `QueryOptions.refetchOnFocus`.
    public var refetchOnFocus: QueryOptionValue<RefetchTrigger, any AnyQuery>?
    /// See `QueryOptions.refetchOnReconnect`.
    public var refetchOnReconnect: QueryOptionValue<RefetchTrigger, any AnyQuery>?
    /// See `QueryOptions.refetchInterval`.
    public var refetchInterval: QueryOptionValue<QueryDuration, any AnyQuery>?
    /// See `QueryOptions.networkMode`.
    public var networkMode: NetworkMode?
    /// See `QueryOptions.cancelOnUnsubscribe`.
    public var cancelOnUnsubscribe: Bool?
    /// See `QueryOptions.refetchIntervalInBackground`.
    public var refetchIntervalInBackground: Bool?
    /// See `QueryOptions.retryOnMount`.
    public var retryOnMount: Bool?
    /// See `QueryOptions.throwOnError`.
    public var throwOnError: ThrowOnError<any AnyQuery>?
    /// See `QueryOptions.meta`.
    public var meta: QueryMeta?
    /// See `QueryOptions.structuralSharing`. A custom function receives and returns the query's data type.
    public var structuralSharing: StructuralSharing<any Sendable>?
    /// See `QueryOptions.queryKeyHashFn`.
    public var queryKeyHashFn: (@Sendable (QueryKey) -> String)?
    /// See `QueryOptions.notifyOnChangeProps`.
    public var notifyOnChangeProps: NotifyOnChangeProps?
    /// See `QueryOptions.persister` (W5-04). Its result must have the query's data type.
    public var persister: QueryPersister<any Sendable>?

    /// Creates defaults; every field is optional.
    public init(
        queryFn: (@Sendable (QueryFunctionContext) async throws -> any Sendable)? = nil,
        enabled: QueryOptionValue<Bool, any AnyQuery>? = nil,
        staleTime: QueryOptionValue<StaleTime, any AnyQuery>? = nil,
        gcTime: QueryDuration? = nil,
        retry: RetryPolicy? = nil,
        retryDelay: RetryDelay? = nil,
        refetchOnMount: QueryOptionValue<RefetchTrigger, any AnyQuery>? = nil,
        refetchOnFocus: QueryOptionValue<RefetchTrigger, any AnyQuery>? = nil,
        refetchOnReconnect: QueryOptionValue<RefetchTrigger, any AnyQuery>? = nil,
        refetchInterval: QueryOptionValue<QueryDuration, any AnyQuery>? = nil,
        networkMode: NetworkMode? = nil,
        cancelOnUnsubscribe: Bool? = nil,
        refetchIntervalInBackground: Bool? = nil,
        retryOnMount: Bool? = nil,
        throwOnError: ThrowOnError<any AnyQuery>? = nil,
        meta: QueryMeta? = nil,
        structuralSharing: StructuralSharing<any Sendable>? = nil,
        queryKeyHashFn: (@Sendable (QueryKey) -> String)? = nil,
        notifyOnChangeProps: NotifyOnChangeProps? = nil,
        persister: QueryPersister<any Sendable>? = nil
    ) {
        self.queryFn = queryFn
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
        self.cancelOnUnsubscribe = cancelOnUnsubscribe
        self.refetchIntervalInBackground = refetchIntervalInBackground
        self.retryOnMount = retryOnMount
        self.throwOnError = throwOnError
        self.meta = meta
        self.structuralSharing = structuralSharing
        self.queryKeyHashFn = queryKeyHashFn
        self.notifyOnChangeProps = notifyOnChangeProps
        self.persister = persister
    }

    /// These defaults with every field that `other` sets replaced by `other`'s value (W3-08).
    public func merging(_ other: QueryDefaults) -> QueryDefaults {
        QueryDefaults(
            queryFn: other.queryFn ?? queryFn,
            enabled: other.enabled ?? enabled,
            staleTime: other.staleTime ?? staleTime,
            gcTime: other.gcTime ?? gcTime,
            retry: other.retry ?? retry,
            retryDelay: other.retryDelay ?? retryDelay,
            refetchOnMount: other.refetchOnMount ?? refetchOnMount,
            refetchOnFocus: other.refetchOnFocus ?? refetchOnFocus,
            refetchOnReconnect: other.refetchOnReconnect ?? refetchOnReconnect,
            refetchInterval: other.refetchInterval ?? refetchInterval,
            networkMode: other.networkMode ?? networkMode,
            cancelOnUnsubscribe: other.cancelOnUnsubscribe ?? cancelOnUnsubscribe,
            refetchIntervalInBackground: other.refetchIntervalInBackground ?? refetchIntervalInBackground,
            retryOnMount: other.retryOnMount ?? retryOnMount,
            throwOnError: other.throwOnError ?? throwOnError,
            meta: other.meta ?? meta,
            structuralSharing: other.structuralSharing ?? structuralSharing,
            queryKeyHashFn: other.queryKeyHashFn ?? queryKeyHashFn,
            notifyOnChangeProps: other.notifyOnChangeProps ?? notifyOnChangeProps,
            persister: other.persister ?? persister
        )
    }
}

/// Internal: what a fetch hands to the fetch function (plain or infinite behaviour).
struct FetchContext<T: Sendable>: Sendable {
    let queryKey: QueryKey
    let queryHash: String
    let client: QueryClient
    let meta: QueryMeta?
    let data: T?
    let direction: FetchDirection?
}

/// Options for one query. Unset (`nil`) fields fall back to `setQueryDefaults`, then the client defaults.
/// Options marked "value or function" also take `.function { query in … }`, evaluated each time they are read.
public struct QueryOptions<T: Sendable>: Sendable {
    /// A value or a function of this query (W2-02).
    public typealias Option<Value: Sendable> = QueryOptionValue<Value, CachedQuery<T>>

    /// The key (required).
    public var queryKey: QueryKey
    /// The function that fetches the data. Runs off the main actor. May come from defaults instead.
    public var queryFn: (@Sendable (QueryFunctionContext) async throws -> T)?
    /// True when the query function is `.skip` (W2-03): the query never fetches by itself.
    public var isSkipped: Bool = false
    /// `false`: never fetches automatically; `refetch()` still works. Default `true`. Value or function.
    public var enabled: Option<Bool>?
    /// Data younger than this is fresh; `.static` = never stale. Default 0. Value or function.
    public var staleTime: Option<StaleTime>?
    /// How long an inactive query stays cached. Default 5 minutes.
    public var gcTime: QueryDuration?
    /// Retries for a failing fetch. Default 3.
    public var retry: RetryPolicy?
    /// Wait before each retry. Default exponential.
    public var retryDelay: RetryDelay?
    /// Refetch when an observer subscribes. Default `.ifStale`. Value or function.
    public var refetchOnMount: Option<RefetchTrigger>?
    /// Refetch when the app comes to the foreground. Default `.ifStale`. Value or function.
    public var refetchOnFocus: Option<RefetchTrigger>?
    /// Refetch when the network comes back. Default `.ifStale`. Value or function.
    public var refetchOnReconnect: Option<RefetchTrigger>?
    /// Poll at this interval while observed. Default off (`nil`, `.zero` or `.infinite` = off). Value or function.
    public var refetchInterval: Option<QueryDuration>?
    /// `.online` (default) pauses fetches while offline; `.always` ignores the network; `.offlineFirst` tries once.
    public var networkMode: NetworkMode?
    /// Put into an empty cache entry as real data. A function runs once, when it is used.
    public var initialData: InitialValue<T>?
    /// Clock time (ms) the `initialData` was fetched; default: now. A function runs once, when it is used.
    public var initialDataUpdatedAt: InitialValue<Int64>?
    /// Shown while pending; never cached.
    public var placeholderData: PlaceholderData<T>?
    /// `true`: when the last observer leaves during a fetch, the running attempt is cancelled and the query
    /// reverts (B16). Default `false`: the attempt finishes, only further retries stop (D20).
    public var cancelOnUnsubscribe: Bool?
    /// `true`: polling continues while the app is unfocused (W2-16). Default `false`.
    public var refetchIntervalInBackground: Bool?
    /// `false`: a new observer does not refetch a query in `error` that has no data (W2-10). Default `true`.
    public var retryOnMount: Bool?
    /// Whether errors are thrown to imperative callers and adapters (W2-05). Default `false`.
    public var throwOnError: ThrowOnError<CachedQuery<T>>?
    /// Free-form data, readable as `query.meta` and in the query function context (W2-06).
    public var meta: QueryMeta?
    /// How new data replaces equal old data (W2-13). Default `.enabled`.
    public var structuralSharing: StructuralSharing<T>?
    /// How the key is hashed into the cache (W2-14). Queries with the same hash are one entry.
    public var queryKeyHashFn: (@Sendable (QueryKey) -> String)?
    /// Which result changes reach listeners and `watch` streams (W3-14). Default `.all`.
    public var notifyOnChangeProps: NotifyOnChangeProps?
    /// Wraps the query function, e.g. to read from or write to storage (W5-04). When set, `networkMode`
    /// defaults to `.offlineFirst`.
    public var persister: QueryPersister<T>?

    var fetchBehavior: (@Sendable (FetchContext<T>) async throws -> T)?

    /// Creates query options.
    public init(
        queryKey: QueryKey,
        queryFn: (@Sendable (QueryFunctionContext) async throws -> T)? = nil,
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
        initialData: InitialValue<T>? = nil,
        initialDataUpdatedAt: InitialValue<Int64>? = nil,
        placeholderData: PlaceholderData<T>? = nil,
        cancelOnUnsubscribe: Bool? = nil,
        refetchIntervalInBackground: Bool? = nil,
        retryOnMount: Bool? = nil,
        throwOnError: ThrowOnError<CachedQuery<T>>? = nil,
        meta: QueryMeta? = nil,
        structuralSharing: StructuralSharing<T>? = nil,
        queryKeyHashFn: (@Sendable (QueryKey) -> String)? = nil,
        notifyOnChangeProps: NotifyOnChangeProps? = nil,
        persister: QueryPersister<T>? = nil
    ) {
        self.queryKey = queryKey
        self.queryFn = queryFn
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
        self.initialData = initialData
        self.initialDataUpdatedAt = initialDataUpdatedAt
        self.placeholderData = placeholderData
        self.cancelOnUnsubscribe = cancelOnUnsubscribe
        self.refetchIntervalInBackground = refetchIntervalInBackground
        self.retryOnMount = retryOnMount
        self.throwOnError = throwOnError
        self.meta = meta
        self.structuralSharing = structuralSharing
        self.queryKeyHashFn = queryKeyHashFn
        self.notifyOnChangeProps = notifyOnChangeProps
        self.persister = persister
    }

    /// Creates options whose query function is `.skip` (W2-03): the query only shows cached data.
    public init(
        queryKey: QueryKey,
        queryFn: SkipToken,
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
        initialData: InitialValue<T>? = nil,
        initialDataUpdatedAt: InitialValue<Int64>? = nil,
        placeholderData: PlaceholderData<T>? = nil,
        cancelOnUnsubscribe: Bool? = nil,
        refetchIntervalInBackground: Bool? = nil,
        retryOnMount: Bool? = nil,
        throwOnError: ThrowOnError<CachedQuery<T>>? = nil,
        meta: QueryMeta? = nil,
        structuralSharing: StructuralSharing<T>? = nil,
        queryKeyHashFn: (@Sendable (QueryKey) -> String)? = nil,
        notifyOnChangeProps: NotifyOnChangeProps? = nil,
        persister: QueryPersister<T>? = nil
    ) {
        self.init(
            queryKey: queryKey, queryFn: nil, enabled: enabled, staleTime: staleTime, gcTime: gcTime,
            retry: retry, retryDelay: retryDelay, refetchOnMount: refetchOnMount, refetchOnFocus: refetchOnFocus,
            refetchOnReconnect: refetchOnReconnect, refetchInterval: refetchInterval, networkMode: networkMode,
            initialData: initialData, initialDataUpdatedAt: initialDataUpdatedAt, placeholderData: placeholderData,
            cancelOnUnsubscribe: cancelOnUnsubscribe, refetchIntervalInBackground: refetchIntervalInBackground,
            retryOnMount: retryOnMount, throwOnError: throwOnError, meta: meta,
            structuralSharing: structuralSharing, queryKeyHashFn: queryKeyHashFn,
            notifyOnChangeProps: notifyOnChangeProps, persister: persister
        )
        self.isSkipped = true
    }

    /// True when every value option equals `other`'s (W3-02). Closures cannot be compared in Swift, so two
    /// functions (query functions, function-valued options) count as equal.
    public func hasSameValues(as other: QueryOptions<T>) -> Bool {
        queryKey == other.queryKey
            && isSkipped == other.isSkipped
            && (queryFn == nil) == (other.queryFn == nil)
            && sameOption(enabled, other.enabled)
            && sameOption(staleTime, other.staleTime)
            && gcTime == other.gcTime
            && sameRetry(retry, other.retry)
            && sameRetryDelay(retryDelay, other.retryDelay)
            && sameOption(refetchOnMount, other.refetchOnMount)
            && sameOption(refetchOnFocus, other.refetchOnFocus)
            && sameOption(refetchOnReconnect, other.refetchOnReconnect)
            && sameOption(refetchInterval, other.refetchInterval)
            && networkMode == other.networkMode
            && cancelOnUnsubscribe == other.cancelOnUnsubscribe
            && refetchIntervalInBackground == other.refetchIntervalInBackground
            && retryOnMount == other.retryOnMount
            && sameThrowOnError(throwOnError, other.throwOnError)
            && sameMeta(meta, other.meta)
            && sameNotifyProps(notifyOnChangeProps, other.notifyOnChangeProps)
    }
}

func sameOption<V, Q>(_ lhs: QueryOptionValue<V, Q>?, _ rhs: QueryOptionValue<V, Q>?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): true
    case let (.value(l)?, .value(r)?): dynamicEquals(l, r)
    case (.function?, .function?): true
    default: false
    }
}

func sameRetry(_ lhs: RetryPolicy?, _ rhs: RetryPolicy?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): true
    case let (.count(l)?, .count(r)?): l == r
    case (.predicate?, .predicate?): true
    default: false
    }
}

func sameRetryDelay(_ lhs: RetryDelay?, _ rhs: RetryDelay?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil), (.exponential?, .exponential?), (.custom?, .custom?): true
    case let (.fixed(l)?, .fixed(r)?): l == r
    default: false
    }
}

func sameThrowOnError<Q>(_ lhs: ThrowOnError<Q>?, _ rhs: ThrowOnError<Q>?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil), (.function?, .function?): true
    case let (.value(l)?, .value(r)?): l == r
    default: false
    }
}

func sameMeta(_ lhs: QueryMeta?, _ rhs: QueryMeta?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): return true
    case let (l?, r?):
        guard Set(l.keys) == Set(r.keys) else { return false }
        return l.allSatisfy { key, value in dynamicEquals(value, r[key]!) }
    default: return false
    }
}

func sameNotifyProps(_ lhs: NotifyOnChangeProps?, _ rhs: NotifyOnChangeProps?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil), (.all?, .all?), (.function?, .function?): true
    case let (.properties(l)?, .properties(r)?): l == r
    default: false
    }
}

/// Internal: options after applying defaults.
struct ResolvedQueryOptions<T: Sendable>: Sendable {
    typealias Option<Value: Sendable> = QueryOptionValue<Value, CachedQuery<T>>

    var queryKey: QueryKey
    var queryHash: String
    var fetchFn: (@Sendable (FetchContext<T>) async throws -> T)?
    var isSkipped: Bool
    var enabled: Option<Bool>
    var staleTime: Option<StaleTime>
    var gcTime: QueryDuration
    var retry: RetryPolicy
    var retryDelay: RetryDelay
    var refetchOnMount: Option<RefetchTrigger>
    var refetchOnFocus: Option<RefetchTrigger>
    var refetchOnReconnect: Option<RefetchTrigger>
    var refetchInterval: Option<QueryDuration>?
    var refetchIntervalInBackground: Bool
    var networkMode: NetworkMode
    var initialData: InitialValue<T>?
    var initialDataUpdatedAt: InitialValue<Int64>?
    var placeholderData: PlaceholderData<T>?
    var cancelOnUnsubscribe: Bool = false
    var retryOnMount: Bool = true
    var throwOnError: ThrowOnError<CachedQuery<T>>
    var meta: QueryMeta?
    var structuralSharing: StructuralSharing<T>
    var notifyOnChangeProps: NotifyOnChangeProps = .all

    /// W2-03: a skipped query is never enabled.
    @MainActor
    func isEnabled(_ query: CachedQuery<T>) -> Bool {
        !isSkipped && enabled.resolve(query)
    }

    /// W2-01/W2-15: the staleTime for `query`, validated.
    @MainActor
    func staleTime(_ query: CachedQuery<T>) -> StaleTime {
        staleTime.resolve(query).validated()
    }

    /// The polling interval in ms, or nil when off.
    @MainActor
    func intervalMilliseconds(_ query: CachedQuery<T>) -> Int64? {
        guard let interval = refetchInterval?.resolve(query).validated("refetchInterval"),
              let ms = interval.milliseconds, ms > 0 else { return nil }
        return ms
    }
}

/// Client-wide defaults for queries and mutations.
public struct DefaultOptions: Sendable {
    /// Defaults for every query.
    public var queries: QueryDefaults
    /// Defaults for every mutation.
    public var mutations: MutationDefaults
    /// Defaults for `dehydrate(client)` (W5-01); options given to the call win.
    public var dehydrate: DehydrateOptions
    /// Defaults for `hydrate(client, state)` (W5-02); options given to the call win.
    public var hydrate: HydrateOptions

    /// Creates client defaults.
    public init(
        queries: QueryDefaults = QueryDefaults(), mutations: MutationDefaults = MutationDefaults(),
        dehydrate: DehydrateOptions = DehydrateOptions(), hydrate: HydrateOptions = HydrateOptions()
    ) {
        self.queries = queries
        self.mutations = mutations
        self.dehydrate = dehydrate
        self.hydrate = hydrate
    }
}
