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
    @ObservationIgnored private var select: @Sendable (Raw) throws -> Data
    /// W2-04: bumped when a new `select` is given; `select` re-runs only for new data or a new version.
    @ObservationIgnored private var selectVersion = 0
    @ObservationIgnored private var selectMemo: SelectMemo?
    @ObservationIgnored private var lastSelected: Data?
    @ObservationIgnored private let listeners = ListenerSet<QueryResult<Data>>()
    @ObservationIgnored private var intervalTask: Task<Void, Never>?
    @ObservationIgnored private var currentInterval: Int64?
    @ObservationIgnored private var staleTask: Task<Void, Never>?
    @ObservationIgnored private var lastData: Raw?
    @ObservationIgnored private var lastQuery: CachedQuery<Raw>?
    /// W2-11: update counts of the query when this observer started watching it.
    @ObservationIgnored private var mountCounts = (data: 0, error: 0)
    @ObservationIgnored private var isAttached = false
    /// W5-05: waits for the client to finish restoring a persisted cache.
    @ObservationIgnored private var restoreListener: Int?

    private struct SelectMemo {
        let version: Int
        let raw: Raw
        let source: (query: ObjectIdentifier, generation: Int)?
        let outcome: Result<Data, any Error>
        let at: Int64
    }

    /// Creates an observer without `select`.
    public convenience init(client: QueryClient, options: QueryOptions<Raw>) where Data == Raw {
        self.init(client: client, options: options, select: { $0 })
    }

    /// Creates an observer whose result data is `select(data)`. The cache keeps the raw data. A throwing `select`
    /// makes the result `error` (W2-04).
    public init(client: QueryClient, options: QueryOptions<Raw>, select: @escaping @Sendable (Raw) throws -> Data) {
        let resolved = client.resolve(options)
        self.client = client
        self.options = options
        self.resolved = resolved
        self.select = select
        self.query = client.queryCache.build(resolved)
        self.result = .empty
        mountCounts = (query.state.dataUpdateCount, query.state.errorUpdateCount)
        if let data = query.state.data {
            lastData = data
            lastQuery = query
        }
        self.result = computeResult(query: query, resolved: resolved, optimistic: true)
        client.queryCache.notify(QueryCacheEvent(kind: .observerResultsUpdated, query: query, observer: self))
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
        if current !== query { switchQuery(to: current) }
        query.setOptions(resolved)
        query.addObserver(self)
        if shouldFetchOnMount() { query.fetch(options: resolved) }
        if restoreListener == nil {
            restoreListener = client.restoreEndListeners.add { [weak self] _ in self?.restoringDidEnd() }
        }
        updateResult()
        updateInterval(force: true)
    }

    /// W5-05: once the persisted cache is restored, the mount rule runs against the restored data.
    private func restoringDidEnd() {
        guard isAttached else { return }
        if shouldFetchOnMount() { query.fetch(options: resolved) }
        updateResult()
    }

    private func detach() {
        isAttached = false
        if let id = restoreListener { client.restoreEndListeners.remove(id) }
        restoreListener = nil
        query.removeObserver(self)
        intervalTask?.cancel()
        intervalTask = nil
        currentInterval = nil
        staleTask?.cancel()
        staleTask = nil
    }

    private func switchQuery(to newQuery: CachedQuery<Raw>) {
        query = newQuery
        mountCounts = (newQuery.state.dataUpdateCount, newQuery.state.errorUpdateCount)
    }

    /// Replaces the options. A new key moves the observer to that query and applies the mount rule (B22).
    /// W3-02: an `observerOptionsUpdated` cache event is sent when a value option changed (closures are not
    /// compared).
    public func setOptions(_ newOptions: QueryOptions<Raw>) {
        let previous = resolved
        let wasEnabled = previous.isEnabled(query)
        let changed = !newOptions.hasSameValues(as: options)
        options = newOptions
        resolved = client.resolve(newOptions)
        if resolved.queryHash != previous.queryHash {
            let old = query
            switchQuery(to: client.queryCache.build(resolved))
            if changed { notifyOptionsUpdated() }
            if isAttached {
                old.removeObserver(self)
                query.setOptions(resolved)
                query.addObserver(self)
                if shouldFetchOnMount() { query.fetch(options: resolved) }
            }
            updateResult()
            updateInterval(force: true)
            return
        }
        if changed { notifyOptionsUpdated() }
        if isAttached {
            query.setOptions(resolved)
            if !wasEnabled && resolved.isEnabled(query) && shouldFetchOnMount() {
                query.fetch(options: resolved)
            }
        }
        updateResult()
        updateInterval(force: wasEnabled != resolved.isEnabled(query))
    }

    private func notifyOptionsUpdated() {
        client.queryCache.notify(QueryCacheEvent(kind: .observerOptionsUpdated, query: query, observer: self))
    }

    /// Replaces the options and the `select` transform (the new `select` runs again, W2-04).
    public func setOptions(_ newOptions: QueryOptions<Raw>, select: @escaping @Sendable (Raw) throws -> Data) {
        self.select = select
        selectVersion += 1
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

    /// Like `refetch(cancelRefetch:)`; with `throwOnError` the fetch error is thrown (W2-05).
    @discardableResult
    public func refetch(cancelRefetch: Bool = true, throwOnError: Bool) async throws -> QueryResult<Data> {
        let task = query.fetch(options: resolved, cancelRefetch: cancelRefetch)
        do {
            _ = try await task.value
        } catch is CancellationError {
        } catch {
            updateResult()
            if throwOnError { throw error }
        }
        updateResult()
        return result
    }

    /// True when the current error should be thrown to the UI by the `throwOnError` option (W2-05):
    /// the result is an error, no fetch runs, and the option says so for this error and query.
    public var shouldThrowError: Bool {
        guard result.isError, !result.isFetching, let error = result.error else { return false }
        return resolved.throwOnError.shouldThrow(error, query)
    }

    // MARK: Rules

    func fetch(direction: FetchDirection?, cancelRefetch: Bool) -> Task<Raw, any Error> {
        query.fetch(options: resolved, cancelRefetch: cancelRefetch, direction: direction)
    }

    /// W2-01/W2-02: a trigger never refetches a `static` query; function triggers are evaluated now.
    private func shouldFetch(on trigger: QueryOptionValue<RefetchTrigger, CachedQuery<Raw>>) -> Bool {
        shouldFetch(on: trigger, query: query, resolved: resolved)
    }

    private func shouldFetch(
        on trigger: QueryOptionValue<RefetchTrigger, CachedQuery<Raw>>,
        query: CachedQuery<Raw>, resolved: ResolvedQueryOptions<Raw>
    ) -> Bool {
        guard resolved.isEnabled(query), !client.isRestoring else { return false }
        let staleTime = resolved.staleTime(query)
        if staleTime == .static { return false }
        switch trigger.resolve(query) {
        case .never: return false
        case .always: return true
        case .ifStale: return query.isStale(staleTime: staleTime)
        }
    }

    /// W2-10: with `retryOnMount = false`, an errored query without data is not refetched on mount.
    private func shouldFetchOnMount() -> Bool {
        shouldFetchOnMount(query: query, resolved: resolved)
    }

    private func shouldFetchOnMount(query: CachedQuery<Raw>, resolved: ResolvedQueryOptions<Raw>) -> Bool {
        guard resolved.isEnabled(query), !client.isRestoring else { return false }
        if query.state.data == nil {
            return !(query.state.status == .error && !resolved.retryOnMount)
        }
        return shouldFetch(on: resolved.refetchOnMount, query: query, resolved: resolved)
    }

    var isEnabled: Bool { resolved.isEnabled(query) }
    var isStaticObserver: Bool { resolved.staleTime(query) == .static }
    /// D27: a disabled observer is never stale.
    var isResultStale: Bool { resolved.isEnabled(query) && query.isStale(staleTime: resolved.staleTime(query)) }
    var cancelsOnUnsubscribe: Bool { resolved.cancelOnUnsubscribe }
    var wantsFocusRefetch: Bool { shouldFetch(on: resolved.refetchOnFocus) }
    var wantsReconnectRefetch: Bool { shouldFetch(on: resolved.refetchOnReconnect) }

    func queryDidUpdate() {
        updateResult()
        updateInterval(force: false)
    }

    func queryWasRemoved() {
        switchQuery(to: client.queryCache.build(resolved))
        if isAttached {
            query.addObserver(self)
            if shouldFetchOnMount() { query.fetch(options: resolved) }
        }
        updateResult()
        updateInterval(force: true)
    }

    /// Polls while attached and enabled; a function interval is re-read on every query update (W2-02).
    /// Polls only while focused unless `refetchIntervalInBackground` (D06, W2-16).
    private func updateInterval(force: Bool) {
        let next = isAttached && resolved.isEnabled(query) ? resolved.intervalMilliseconds(query) : nil
        guard force || next != currentInterval else { return }
        intervalTask?.cancel()
        intervalTask = nil
        currentInterval = next
        guard let ms = next else { return }
        let clock = client.clock
        intervalTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await clock.sleep(milliseconds: ms) } catch { return }
                // cancel() can't stop a loop that already woke; a newer interval may have replaced it.
                guard let self, !Task.isCancelled else { return }
                if !self.client.isRestoring,
                   self.client.focusManager.isFocused || self.resolved.refetchIntervalInBackground {
                    self.query.fetch(options: self.resolved)
                }
            }
        }
    }

    /// Re-computes the result when fresh data turns stale by time (so `isStale` flips without another write).
    private func updateStaleTimer() {
        staleTask?.cancel()
        staleTask = nil
        guard isAttached, resolved.isEnabled(query), !result.isStale,
              let ms = query.timeUntilStale(staleTime: resolved.staleTime(query)) else { return }
        let clock = client.clock
        staleTask = Task { [weak self] in
            do { try await clock.sleepHousekeeping(milliseconds: ms + 1) } catch { return }
            // cancel() can't stop a timer that already woke; a newer timer owns staleTask then.
            guard let self, !Task.isCancelled else { return }
            self.staleTask = nil
            self.updateResult()
        }
    }

    // MARK: Result

    private func updateResult() {
        if let data = query.state.data {
            lastData = data
            lastQuery = query
        }
        let next = computeResult(query: query, resolved: resolved, optimistic: false)
        if !next.hasSameContent(as: result) {
            let previous = result
            result = next
            publish(next, previous: previous)
        }
        updateStaleTimer()
    }

    /// Tells listeners (filtered by `notifyOnChangeProps`, W3-14) and the cache, in one notify batch (W3-12).
    private func publish(_ next: QueryResult<Data>, previous: QueryResult<Data>) {
        let notifyManager = client.notifyManager
        notifyManager.batch {
            if shouldNotifyListeners(next, previous: previous) {
                for listener in listeners.functions {
                    notifyManager.schedule { listener(next) }
                }
            }
            client.queryCache.notify(QueryCacheEvent(kind: .observerResultsUpdated, query: query, observer: self))
        }
    }

    /// W3-14: with a property list, only a change of a listed property (plus `error` when `throwOnError` is set)
    /// reaches listeners.
    private func shouldNotifyListeners(_ next: QueryResult<Data>, previous: QueryResult<Data>) -> Bool {
        guard case .properties(var properties) = resolved.notifyOnChangeProps.resolve() else { return true }
        if case .value(false) = resolved.throwOnError {} else { properties.insert(.error) }
        return properties.contains { next.differs(from: previous, in: $0) }
    }

    // MARK: Optimistic results (W3-13)

    /// The result `options` would give now, without subscribing (the first frame of a screen). It shows the
    /// fetch that subscribing would start. When `options` point at this observer's query, `result` is updated
    /// to it (without telling listeners).
    public func getOptimisticResult(_ options: QueryOptions<Raw>) -> QueryResult<Data> {
        let resolved = client.resolve(options)
        let target = client.queryCache.build(resolved)
        let optimistic = computeResult(query: target, resolved: resolved, optimistic: true)
        if target === query, !optimistic.hasSameContent(as: result) {
            result = optimistic
        }
        return optimistic
    }

    /// Fetches the query for `options` (with these options, even if the cached query was re-created) and
    /// returns its result: when the fetch ends, or earlier when data is written to the query meanwhile.
    /// Throws the fetch error.
    public func fetchOptimistic(_ options: QueryOptions<Raw>) async throws -> QueryResult<Data> {
        let resolved = client.resolve(options)
        let target = client.queryCache.build(resolved)
        let task = target.fetch(options: resolved)
        try await Self.waitForFetchOrData(target, task: task, cache: client.queryCache)
        return computeResult(query: target, resolved: resolved, optimistic: false)
    }

    /// Ends when `task` ends (throwing its error) or when `query` gets a data write before that.
    static func waitForFetchOrData(
        _ query: CachedQuery<Raw>, task: Task<Raw, any Error>, cache: QueryCache
    ) async throws {
        let waiter = OnceContinuation()
        let subscription = cache.subscribe { (event: QueryCacheEvent) in
            guard event.query === query, event.action == .success else { return }
            waiter.resume(with: .success(()))
        }
        defer { subscription.cancel() }
        let fetchWatcher = Task { @MainActor in
            do {
                _ = try await task.value
                waiter.resume(with: .success(()))
            } catch {
                waiter.resume(with: .failure(error))
            }
        }
        defer { fetchWatcher.cancel() }
        try await waiter.wait()
    }

    /// W2-04: runs `select` unless the data instance (same query and data generation; for placeholder data, data
    /// equal to the memoised data) and the select are unchanged; then the memoised outcome (value or error, with its time) is reused.
    private func runSelect(_ raw: Raw, from source: CachedQuery<Raw>?) -> (outcome: Result<Data, any Error>, at: Int64) {
        let sourceID = source.map { (query: ObjectIdentifier($0), generation: $0.dataGeneration) }
        if let memo = selectMemo, memo.version == selectVersion {
            let same: Bool
            switch (memo.source, sourceID) {
            case let (old?, new?): same = old.query == new.query && old.generation == new.generation
            // Placeholder data (e.g. the previous query's data) reuses the outcome when it equals the memoised data.
            case (_, nil): same = dynamicEquals(memo.raw, raw)
            case (nil, _?): same = false
            }
            if same { return (memo.outcome, memo.at) }
        }
        let outcome: Result<Data, any Error>
        do {
            let selected = try select(raw)
            lastSelected = selected
            outcome = .success(selected)
        } catch {
            outcome = .failure(error)
        }
        let at = client.clock.now()
        selectMemo = SelectMemo(version: selectVersion, raw: raw, source: sourceID, outcome: outcome, at: at)
        return (outcome, at)
    }

    private func computeResult(
        query: CachedQuery<Raw>, resolved: ResolvedQueryOptions<Raw>, optimistic: Bool
    ) -> QueryResult<Data> {
        let state = query.state
        let counts = query === self.query ? mountCounts : (data: 0, error: 0)
        var status = state.status
        var fetchStatus = state.fetchStatus
        var error = state.error
        var errorUpdatedAt = state.errorUpdatedAt
        var data: Data?
        var isPlaceholder = false
        if optimistic, fetchStatus == .idle, shouldFetchOnMount(query: query, resolved: resolved) {
            fetchStatus = query.canFetch(networkMode: resolved.networkMode) ? .fetching : .paused
        }
        if let raw = state.data {
            let selected = runSelect(raw, from: query)
            switch selected.outcome {
            case .success(let value):
                data = value
            case .failure(let selectError):
                data = lastSelected
                status = .error
                error = selectError
                errorUpdatedAt = selected.at
            }
        } else if status == .pending, let placeholder = resolved.placeholderData,
                  let raw = placeholder.resolve(previous: lastData, previousQuery: lastQuery) {
            let selected = runSelect(raw, from: nil)
            switch selected.outcome {
            case .success(let value):
                data = value
                status = .success
                isPlaceholder = true
            case .failure(let selectError):
                status = .error
                error = selectError
                errorUpdatedAt = selected.at
            }
        }
        return QueryResult(
            data: data,
            dataUpdatedAt: state.dataUpdatedAt,
            error: error,
            errorUpdatedAt: errorUpdatedAt,
            failureCount: state.failureCount,
            failureReason: state.failureReason,
            status: status,
            fetchStatus: fetchStatus,
            isPlaceholderData: isPlaceholder,
            isStale: resolved.isEnabled(query) && query.isStale(staleTime: resolved.staleTime(query)),
            isFetched: state.dataUpdateCount > 0 || state.errorUpdateCount > 0,
            isFetchedAfterMount: state.dataUpdateCount > counts.data || state.errorUpdateCount > counts.error,
            isEnabled: resolved.isEnabled(query),
            isInvalidated: state.isInvalidated,
            fetchDirection: state.fetchDirection,
            refetchAction: { [weak self] cancelRefetch in
                await self?.refetch(cancelRefetch: cancelRefetch)
            }
        )
    }
}
