import Foundation

/// Whether a query has data.
public enum QueryStatus: Sendable, Hashable {
    /// No data yet.
    case pending
    /// Has data.
    case success
    /// The last fetch failed.
    case error
}

/// Whether a query function is running.
public enum FetchStatus: Sendable, Hashable {
    /// The function is running.
    case fetching
    /// It wants to run but the device is offline.
    case paused
    /// Not fetching.
    case idle
}

/// What the cache stores for one query.
public struct QueryState<T: Sendable>: Sendable {
    /// Last successful data; kept when a later fetch fails.
    public var data: T?
    /// Clock time (ms) of the last data write; 0 if none.
    public var dataUpdatedAt: Int64 = 0
    /// Last error; cleared by a successful fetch or a data write.
    public var error: (any Error)?
    /// Clock time (ms) of the last error; 0 if none.
    public var errorUpdatedAt: Int64 = 0
    /// Failed attempts in the current fetch.
    public var failureCount: Int = 0
    /// Error of the last failed attempt in the current fetch.
    public var failureReason: (any Error)?
    /// `pending`, `success` or `error`.
    public var status: QueryStatus = .pending
    /// `fetching`, `paused` or `idle`.
    public var fetchStatus: FetchStatus = .idle
    /// Set by `invalidateQueries`; cleared by a successful fetch or a data write.
    public var isInvalidated: Bool = false
    /// Infinite queries: the direction of the running fetch, or of the last failed fetch.
    public var fetchDirection: FetchDirection?
    /// Number of data writes (successful fetches and `setQueryData`; not `initialData`).
    public var dataUpdateCount: Int = 0
    /// Number of error writes.
    public var errorUpdateCount: Int = 0

    /// Creates an empty (pending, idle) state.
    public init() {}
}

/// What an observer sees: the query state, after `select` and `placeholderData`, plus derived flags.
public struct QueryResult<T: Sendable>: Sendable {
    /// The (selected) data, or the placeholder.
    public let data: T?
    /// Clock time (ms) of the last data write.
    public let dataUpdatedAt: Int64
    /// The last error.
    public let error: (any Error)?
    /// Clock time (ms) of the last error.
    public let errorUpdatedAt: Int64
    /// Failed attempts in the current fetch.
    public let failureCount: Int
    /// Error of the last failed attempt.
    public let failureReason: (any Error)?
    /// `pending`, `success` (also while showing placeholder data) or `error`.
    public let status: QueryStatus
    /// `fetching`, `paused` or `idle`.
    public let fetchStatus: FetchStatus
    /// True when `data` is placeholder data.
    public let isPlaceholderData: Bool
    /// True when the data is stale for this observer's `staleTime` (computed when the result was made).
    public let isStale: Bool
    /// True once data or an error has been written (`setQueryData` counts).
    public let isFetched: Bool
    /// True once data or an error has been written since this observer started watching the query (W2-11).
    public let isFetchedAfterMount: Bool
    /// The resolved `enabled` (false for a `.skip` query function) (W2-11).
    public let isEnabled: Bool
    /// True after `invalidateQueries` until the next data write.
    public let isInvalidated: Bool
    /// Infinite queries: direction of the running (or last failed) page fetch.
    public let fetchDirection: FetchDirection?
    let refetchAction: (@MainActor @Sendable (Bool) async -> Void)?

    init(
        data: T?, dataUpdatedAt: Int64, error: (any Error)?, errorUpdatedAt: Int64,
        failureCount: Int, failureReason: (any Error)?, status: QueryStatus, fetchStatus: FetchStatus,
        isPlaceholderData: Bool, isStale: Bool, isFetched: Bool, isFetchedAfterMount: Bool, isEnabled: Bool,
        isInvalidated: Bool,
        fetchDirection: FetchDirection?, refetchAction: (@MainActor @Sendable (Bool) async -> Void)?
    ) {
        self.data = data
        self.dataUpdatedAt = dataUpdatedAt
        self.error = error
        self.errorUpdatedAt = errorUpdatedAt
        self.failureCount = failureCount
        self.failureReason = failureReason
        self.status = status
        self.fetchStatus = fetchStatus
        self.isPlaceholderData = isPlaceholderData
        self.isStale = isStale
        self.isFetched = isFetched
        self.isFetchedAfterMount = isFetchedAfterMount
        self.isEnabled = isEnabled
        self.isInvalidated = isInvalidated
        self.fetchDirection = fetchDirection
        self.refetchAction = refetchAction
    }

    /// A pending, idle result with no data (what a view shows before it is attached).
    public static var empty: QueryResult<T> {
        QueryResult(
            data: nil, dataUpdatedAt: 0, error: nil, errorUpdatedAt: 0, failureCount: 0, failureReason: nil,
            status: .pending, fetchStatus: .idle, isPlaceholderData: false, isStale: true, isFetched: false,
            isFetchedAfterMount: false, isEnabled: true, isInvalidated: false, fetchDirection: nil, refetchAction: nil
        )
    }

    /// `status == .pending`.
    public var isPending: Bool { status == .pending }
    /// `status == .success`.
    public var isSuccess: Bool { status == .success }
    /// `status == .error`.
    public var isError: Bool { status == .error }
    /// `fetchStatus == .fetching`.
    public var isFetching: Bool { fetchStatus == .fetching }
    /// `fetchStatus == .paused`.
    public var isPaused: Bool { fetchStatus == .paused }
    /// First load: `isPending && isFetching`.
    public var isLoading: Bool { isPending && isFetching }
    /// Background refetch: `isFetching && !isPending`.
    public var isRefetching: Bool { isFetching && !isPending }

    /// Fetches again. `cancelRefetch` (default true) cancels a running fetch first; false joins it.
    @MainActor
    public func refetch(cancelRefetch: Bool = true) async {
        await refetchAction?(cancelRefetch)
    }

    func sameError(as other: QueryResult<T>) -> Bool {
        switch (error, other.error) {
        case (nil, nil): return true
        case let (l?, r?): return dynamicEquals(l, r) || errorUpdatedAt == other.errorUpdatedAt
        default: return false
        }
    }

    /// Equality used for emission (B04, D02): everything except `dataUpdatedAt` (and `errorUpdatedAt` for an
    /// equal error) and the refetch action;
    /// `data` compares with `==` when its runtime type is `Equatable`, otherwise always "changed".
    func hasSameContent(as other: QueryResult<T>) -> Bool {
        status == other.status
            && fetchStatus == other.fetchStatus
            && sameError(as: other)
            && failureCount == other.failureCount
            && (failureReason == nil) == (other.failureReason == nil)
            && isPlaceholderData == other.isPlaceholderData
            && isStale == other.isStale
            && isFetched == other.isFetched
            && isFetchedAfterMount == other.isFetchedAfterMount
            && isEnabled == other.isEnabled
            && isInvalidated == other.isInvalidated
            && fetchDirection == other.fetchDirection
            && dynamicEquals(data, other.data)
    }
}

/// A property of `QueryResult`, for `notifyOnChangeProps` (W3-14).
public enum QueryResultProperty: String, Sendable, Hashable, CaseIterable {
    /// `data`.
    case data
    /// `dataUpdatedAt`.
    case dataUpdatedAt
    /// `error`.
    case error
    /// `errorUpdatedAt`.
    case errorUpdatedAt
    /// `failureCount`.
    case failureCount
    /// `failureReason`.
    case failureReason
    /// `status`.
    case status
    /// `fetchStatus`.
    case fetchStatus
    /// `isPlaceholderData`.
    case isPlaceholderData
    /// `isStale`.
    case isStale
    /// `isFetched`.
    case isFetched
    /// `isFetchedAfterMount`.
    case isFetchedAfterMount
    /// `isEnabled`.
    case isEnabled
    /// `isInvalidated`.
    case isInvalidated
    /// `fetchDirection`.
    case fetchDirection
    /// `isPending`.
    case isPending
    /// `isSuccess`.
    case isSuccess
    /// `isError`.
    case isError
    /// `isFetching`.
    case isFetching
    /// `isPaused`.
    case isPaused
    /// `isLoading`.
    case isLoading
    /// `isRefetching`.
    case isRefetching
}

/// Which result changes reach an observer's listeners and `watch` streams (W3-14). Default `.all`.
/// SwiftUI views do not need it: Observation already redraws only for the properties a view reads.
public enum NotifyOnChangeProps: Sendable, ExpressibleByArrayLiteral {
    /// Every change.
    case all
    /// Only changes of these properties (plus `error` when `throwOnError` is set, as in TanStack).
    case properties(Set<QueryResultProperty>)
    /// Decided each time a result changes.
    case function(@MainActor @Sendable () -> NotifyOnChangeProps)

    /// `.properties` from an array literal: `notifyOnChangeProps: [.data, .error]`.
    public init(arrayLiteral elements: QueryResultProperty...) {
        self = .properties(Set(elements))
    }

    /// The `.all` or `.properties` value (a function is called, once).
    @MainActor
    public func resolve() -> NotifyOnChangeProps {
        switch self {
        case .all, .properties: self
        case .function(let fn):
            switch fn() {
            case .function: .all
            case let other: other
            }
        }
    }
}

extension QueryResult {
    /// True when `property` differs between this result and `other` (same comparison as emission).
    func differs(from other: QueryResult<T>, in property: QueryResultProperty) -> Bool {
        switch property {
        case .data: !dynamicEquals(data, other.data)
        case .dataUpdatedAt: dataUpdatedAt != other.dataUpdatedAt
        case .error: !sameError(as: other)
        case .errorUpdatedAt: errorUpdatedAt != other.errorUpdatedAt
        case .failureCount: failureCount != other.failureCount
        case .failureReason: (failureReason == nil) != (other.failureReason == nil)
        case .status: status != other.status
        case .fetchStatus: fetchStatus != other.fetchStatus
        case .isPlaceholderData: isPlaceholderData != other.isPlaceholderData
        case .isStale: isStale != other.isStale
        case .isFetched: isFetched != other.isFetched
        case .isFetchedAfterMount: isFetchedAfterMount != other.isFetchedAfterMount
        case .isEnabled: isEnabled != other.isEnabled
        case .isInvalidated: isInvalidated != other.isInvalidated
        case .fetchDirection: fetchDirection != other.fetchDirection
        case .isPending: isPending != other.isPending
        case .isSuccess: isSuccess != other.isSuccess
        case .isError: isError != other.isError
        case .isFetching: isFetching != other.isFetching
        case .isPaused: isPaused != other.isPaused
        case .isLoading: isLoading != other.isLoading
        case .isRefetching: isRefetching != other.isRefetching
        }
    }
}
