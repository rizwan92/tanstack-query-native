import Foundation

/// How often a failed function is retried.
public enum RetryPolicy: Sendable, ExpressibleByIntegerLiteral {
    /// Retry up to this many times (0 = no retry).
    case count(Int)
    /// Retry while the predicate returns true. `failureCount` = failures before this one (0 on the first failure).
    case predicate(@Sendable (_ failureCount: Int, _ error: any Error) -> Bool)

    /// No retry.
    public static let never = RetryPolicy.count(0)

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

    func milliseconds(attempt: Int, error: any Error) -> Int64 {
        switch self {
        case .exponential:
            let exp = min(attempt, 30)
            return min(1000 * (Int64(1) << Int64(exp)), 30_000)
        case .fixed(let duration):
            return duration.milliseconds ?? Int64.max / 2
        case .custom(let fn):
            return fn(attempt, error).milliseconds ?? Int64.max / 2
        }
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
    /// Ignore the network state.
    case always
}

/// The direction of an infinite-query page fetch.
public enum FetchDirection: Sendable, Hashable {
    /// `fetchNextPage()`.
    case forward
    /// `fetchPreviousPage()`.
    case backward
}

/// What a query function receives.
public struct QueryFunctionContext: Sendable {
    /// The key of the query being fetched.
    public let queryKey: QueryKey

    /// Creates a context.
    public init(queryKey: QueryKey) { self.queryKey = queryKey }
}

/// Data shown while a query is pending, never written to the cache.
public enum PlaceholderData<T: Sendable>: Sendable {
    /// A fixed placeholder.
    case value(T)
    /// Computed from this observer's previous data (keep previous data while the key changes).
    case function(@Sendable (_ previousData: T?) -> T?)

    /// Keeps showing the observer's previous data while the new key loads.
    public static var keepPreviousData: PlaceholderData<T> { .function { $0 } }

    func resolve(previous: T?) -> T? {
        switch self {
        case .value(let value): value
        case .function(let fn): fn(previous)
        }
    }
}

/// Untyped query options used as defaults (client-wide or by key prefix). `nil` = not set.
public struct QueryDefaults: Sendable {
    /// A default query function; its result must have the query's data type.
    public var queryFn: (@Sendable (QueryFunctionContext) async throws -> any Sendable)?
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
    /// See `QueryOptions.cancelOnUnsubscribe`.
    public var cancelOnUnsubscribe: Bool?

    /// Creates defaults; every field is optional.
    public init(
        queryFn: (@Sendable (QueryFunctionContext) async throws -> any Sendable)? = nil,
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
        cancelOnUnsubscribe: Bool? = nil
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
    }
}

/// Internal: what a fetch hands to the fetch function (plain or infinite behaviour).
struct FetchContext<T: Sendable>: Sendable {
    let queryKey: QueryKey
    let data: T?
    let direction: FetchDirection?
}

/// Options for one query. Unset (`nil`) fields fall back to `setQueryDefaults`, then the client defaults.
public struct QueryOptions<T: Sendable>: Sendable {
    /// The key (required).
    public var queryKey: QueryKey
    /// The function that fetches the data. Runs off the main actor. May come from defaults instead.
    public var queryFn: (@Sendable (QueryFunctionContext) async throws -> T)?
    /// `false`: never fetches automatically; `refetch()` still works. Default `true`.
    public var enabled: Bool?
    /// Data younger than this is fresh. Default 0.
    public var staleTime: QueryDuration?
    /// How long an inactive query stays cached. Default 5 minutes.
    public var gcTime: QueryDuration?
    /// Retries for a failing fetch. Default 3.
    public var retry: RetryPolicy?
    /// Wait before each retry. Default exponential.
    public var retryDelay: RetryDelay?
    /// Refetch when an observer subscribes. Default `.ifStale`.
    public var refetchOnMount: RefetchTrigger?
    /// Refetch when the app comes to the foreground. Default `.ifStale`.
    public var refetchOnFocus: RefetchTrigger?
    /// Refetch when the network comes back. Default `.ifStale`.
    public var refetchOnReconnect: RefetchTrigger?
    /// Poll at this interval while observed. Default off (`nil`, `.zero` or `.infinite` = off).
    public var refetchInterval: QueryDuration?
    /// `.online` (default) pauses fetches while offline; `.always` ignores the network.
    public var networkMode: NetworkMode?
    /// Put into an empty cache entry as real data.
    public var initialData: T?
    /// Clock time (ms) the `initialData` was fetched; default: now.
    public var initialDataUpdatedAt: Int64?
    /// Shown while pending; never cached.
    public var placeholderData: PlaceholderData<T>?
    /// `true`: when the last observer leaves during a fetch, the running attempt is cancelled and the query
    /// reverts (B16). Default `false`: the attempt finishes, only further retries stop (D20).
    public var cancelOnUnsubscribe: Bool?

    var fetchBehavior: (@Sendable (FetchContext<T>) async throws -> T)?

    /// Creates query options.
    public init(
        queryKey: QueryKey,
        queryFn: (@Sendable (QueryFunctionContext) async throws -> T)? = nil,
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
        initialData: T? = nil,
        initialDataUpdatedAt: Int64? = nil,
        placeholderData: PlaceholderData<T>? = nil,
        cancelOnUnsubscribe: Bool? = nil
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
    }

    var overrides: QueryDefaults {
        QueryDefaults(
            enabled: enabled, staleTime: staleTime, gcTime: gcTime, retry: retry, retryDelay: retryDelay,
            refetchOnMount: refetchOnMount, refetchOnFocus: refetchOnFocus,
            refetchOnReconnect: refetchOnReconnect, refetchInterval: refetchInterval, networkMode: networkMode,
            cancelOnUnsubscribe: cancelOnUnsubscribe
        )
    }
}

/// Internal: options after applying defaults.
struct ResolvedQueryOptions<T: Sendable>: Sendable {
    var queryKey: QueryKey
    var fetchFn: (@Sendable (FetchContext<T>) async throws -> T)?
    var enabled: Bool
    var staleTime: QueryDuration
    var gcTime: QueryDuration
    var retry: RetryPolicy
    var retryDelay: RetryDelay
    var refetchOnMount: RefetchTrigger
    var refetchOnFocus: RefetchTrigger
    var refetchOnReconnect: RefetchTrigger
    var refetchInterval: QueryDuration?
    var networkMode: NetworkMode
    var initialData: T?
    var initialDataUpdatedAt: Int64?
    var placeholderData: PlaceholderData<T>?
    var cancelOnUnsubscribe: Bool = false

    var intervalMilliseconds: Int64? {
        guard let ms = refetchInterval?.milliseconds, ms > 0 else { return nil }
        return ms
    }
}

/// Client-wide defaults for queries and mutations.
public struct DefaultOptions: Sendable {
    /// Defaults for every query.
    public var queries: QueryDefaults
    /// Defaults for every mutation.
    public var mutations: MutationDefaults

    /// Creates client defaults.
    public init(queries: QueryDefaults = QueryDefaults(), mutations: MutationDefaults = MutationDefaults()) {
        self.queries = queries
        self.mutations = mutations
    }
}
