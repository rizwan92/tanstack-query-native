import Foundation
import Observation

/// Watches one query: subscribes to it, applies the mount / focus / reconnect / interval rules,
/// `select` and `placeholderData`, and publishes a `QueryResult`.
///
/// `result` is `@Observable` (SwiftUI redraws from it). Non-SwiftUI code calls `subscribe(_:)`
/// or uses `QueryClient.watch(_:)`. The observer acts on the query only while it has a subscription.
@MainActor
@Observable
public final class QueryObserver<Raw: Sendable, Data: Sendable>: QueryObserverHandle {
    /// The latest result. Replaced only when its content changes (B04).
    public private(set) var result: QueryResult<Data>

    /// The client this observer reads from.
    @ObservationIgnored public let client: QueryClient
    /// The options as given.
    @ObservationIgnored public private(set) var options: QueryOptions<Raw>
    /// The query this observer currently watches.
    @ObservationIgnored public private(set) var query: CachedQuery<Raw>
    @ObservationIgnored private(set) var resolved: ResolvedQueryOptions<Raw>
    @ObservationIgnored private var select: @Sendable (Raw) -> Data
    @ObservationIgnored private let listeners = ListenerSet<QueryResult<Data>>()
    @ObservationIgnored private var intervalTask: Task<Void, Never>?
    @ObservationIgnored private var lastData: Raw?
    @ObservationIgnored private var isAttached = false

    /// Creates an observer without `select`.
    public convenience init(client: QueryClient, options: QueryOptions<Raw>) where Data == Raw {
        self.init(client: client, options: options, select: { $0 })
    }

    /// Creates an observer whose result data is `select(data)`. The cache keeps the raw data.
    public init(client: QueryClient, options: QueryOptions<Raw>, select: @escaping @Sendable (Raw) -> Data) {
        let resolved = client.resolve(options)
        self.client = client
        self.options = options
        self.resolved = resolved
        self.select = select
        self.query = client.queryCache.build(resolved)
        self.result = .empty
        if let data = query.state.data { lastData = data }
        self.result = computeResult(optimistic: true)
    }

    /// True while the observer has at least one subscription.
    public var isSubscribed: Bool { isAttached }

    /// Starts watching: the first subscription attaches to the query (mount rule, interval).
    /// `listener` is called with every new result. Cancel the returned subscription to stop.
    @discardableResult
    public func subscribe(_ listener: @escaping @MainActor (QueryResult<Data>) -> Void = { _ in }) -> QuerySubscription {
        let id = listeners.add(listener)
        if !isAttached { attach() }
        return QuerySubscription { [weak self] in self?.removeListener(id) }
    }

    private func removeListener(_ id: Int) {
        listeners.remove(id)
        if listeners.isEmpty && isAttached { detach() }
    }

    private func attach() {
        isAttached = true
        let current = client.queryCache.build(resolved)
        if current !== query { query = current }
        query.setOptions(resolved)
        query.addObserver(self)
        if shouldFetchOnMount() { query.fetch(options: resolved) }
        updateResult()
        updateInterval()
    }

    private func detach() {
        isAttached = false
        query.removeObserver(self)
        intervalTask?.cancel()
        intervalTask = nil
    }

    /// Replaces the options. A new key moves the observer to that query and applies the mount rule (B22).
    public func setOptions(_ newOptions: QueryOptions<Raw>) {
        let previousKey = options.queryKey
        let previous = resolved
        options = newOptions
        resolved = client.resolve(newOptions)
        if newOptions.queryKey != previousKey {
            let old = query
            query = client.queryCache.build(resolved)
            if isAttached {
                old.removeObserver(self)
                query.setOptions(resolved)
                query.addObserver(self)
                if shouldFetchOnMount() { query.fetch(options: resolved) }
            }
        } else if isAttached {
            query.setOptions(resolved)
            if !previous.enabled && resolved.enabled && shouldFetchOnMount() {
                query.fetch(options: resolved)
            }
        }
        if previous.intervalMilliseconds != resolved.intervalMilliseconds || previous.enabled != resolved.enabled {
            updateInterval()
        }
        updateResult()
    }

    /// Replaces the options and the `select` transform.
    public func setOptions(_ newOptions: QueryOptions<Raw>, select: @escaping @Sendable (Raw) -> Data) {
        self.select = select
        setOptions(newOptions)
    }

    /// Fetches now (works with `enabled = false`). `cancelRefetch` (default true) restarts a running fetch.
    @discardableResult
    public func refetch(cancelRefetch: Bool = true) async -> QueryResult<Data> {
        let task = query.fetch(options: resolved, cancelRefetch: cancelRefetch)
        _ = try? await task.value
        updateResult()
        return result
    }

    // MARK: Rules

    func fetch(direction: FetchDirection?, cancelRefetch: Bool) -> Task<Raw, any Error> {
        query.fetch(options: resolved, cancelRefetch: cancelRefetch, direction: direction)
    }

    private func shouldFetch(on trigger: RefetchTrigger) -> Bool {
        switch trigger {
        case .never: false
        case .always: true
        case .ifStale: query.isStale(staleTime: resolved.staleTime)
        }
    }

    private func shouldFetchOnMount() -> Bool {
        guard resolved.enabled else { return false }
        if query.state.data == nil { return true }
        return shouldFetch(on: resolved.refetchOnMount)
    }

    var isEnabled: Bool { resolved.enabled }
    /// D27: a disabled observer is never stale.
    var isResultStale: Bool { resolved.enabled && query.isStale(staleTime: resolved.staleTime) }
    var cancelsOnUnsubscribe: Bool { resolved.cancelOnUnsubscribe }
    var wantsFocusRefetch: Bool { resolved.enabled && shouldFetch(on: resolved.refetchOnFocus) }
    var wantsReconnectRefetch: Bool { resolved.enabled && shouldFetch(on: resolved.refetchOnReconnect) }

    func queryDidUpdate() {
        updateResult()
    }

    func queryWasRemoved() {
        query = client.queryCache.build(resolved)
        if isAttached {
            query.addObserver(self)
            if shouldFetchOnMount() { query.fetch(options: resolved) }
        }
        updateResult()
    }

    private func updateInterval() {
        intervalTask?.cancel()
        intervalTask = nil
        guard isAttached, resolved.enabled, let ms = resolved.intervalMilliseconds else { return }
        let clock = client.clock
        intervalTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await clock.sleep(milliseconds: ms) } catch { return }
                guard let self else { return }
                if self.client.focusManager.isFocused { self.query.fetch(options: self.resolved) }
            }
        }
    }

    // MARK: Result

    private func updateResult() {
        if let data = query.state.data { lastData = data }
        let next = computeResult(optimistic: false)
        guard !next.hasSameContent(as: result) else { return }
        result = next
        listeners.emit(next)
    }

    private func computeResult(optimistic: Bool) -> QueryResult<Data> {
        let state = query.state
        var status = state.status
        var fetchStatus = state.fetchStatus
        var data: Data?
        var isPlaceholder = false
        if optimistic, fetchStatus == .idle, shouldFetchOnMount() {
            fetchStatus = query.canFetch(networkMode: resolved.networkMode) ? .fetching : .paused
        }
        if let raw = state.data {
            data = select(raw)
        } else if status == .pending, let placeholder = resolved.placeholderData,
                  let raw = placeholder.resolve(previous: lastData) {
            data = select(raw)
            status = .success
            isPlaceholder = true
        }
        return QueryResult(
            data: data,
            dataUpdatedAt: state.dataUpdatedAt,
            error: state.error,
            errorUpdatedAt: state.errorUpdatedAt,
            failureCount: state.failureCount,
            failureReason: state.failureReason,
            status: status,
            fetchStatus: fetchStatus,
            isPlaceholderData: isPlaceholder,
            isStale: isResultStale,
            isFetched: state.dataUpdateCount > 0 || state.errorUpdateCount > 0,
            isInvalidated: state.isInvalidated,
            fetchDirection: state.fetchDirection,
            refetchAction: { [weak self] cancelRefetch in
                await self?.refetch(cancelRefetch: cancelRefetch)
            }
        )
    }
}
