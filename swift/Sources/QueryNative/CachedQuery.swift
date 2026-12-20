import Foundation
import Observation

/// A read-only, type-erased view of a cached query (used by filters and predicates).
@MainActor
public protocol AnyQuery: AnyObject {
    /// The query key.
    var queryKey: QueryKey { get }
    /// The cache identity of the key (W2-14): `queryKeyHashFn(queryKey)`, by default `queryKey.hash`.
    var queryHash: String { get }
    /// The `meta` of the latest options (W2-06).
    var meta: QueryMeta? { get }
    /// Number of subscribed observers.
    var observerCount: Int { get }
    /// True with at least one observer.
    var isActive: Bool { get }
    /// True when the data is stale (for any observer, or for the query's own `staleTime` if unobserved).
    var isStale: Bool { get }
    /// The query status.
    var status: QueryStatus { get }
    /// The fetch status.
    var fetchStatus: FetchStatus { get }
    /// True after `invalidateQueries` until the next data write.
    var isInvalidated: Bool { get }
    /// Clock time (ms) of the last data write.
    var dataUpdatedAt: Int64 { get }
}

/// Internal operations the client runs on any query.
@MainActor
protocol ManagedQuery: AnyQuery {
    var isDisabled: Bool { get }
    var isStatic: Bool { get }
    func invalidate()
    func startRefetch(cancelRefetch: Bool) -> Task<(any Error)?, Never>
    func cancel(revert: Bool)
    func reset()
    func destroy()
    func onFocus()
    func onOnline()
}

/// Internal: what a query needs from its observers.
@MainActor
protocol QueryObserverHandle: AnyObject {
    var isEnabled: Bool { get }
    var isStaticObserver: Bool { get }
    var isResultStale: Bool { get }
    var wantsFocusRefetch: Bool { get }
    var wantsReconnectRefetch: Bool { get }
    var cancelsOnUnsubscribe: Bool { get }
    func queryDidUpdate()
    func queryWasRemoved()
}

/// One cache entry: the state for one key, its running fetch, observers and garbage-collection timer.
@MainActor
@Observable
public final class CachedQuery<T: Sendable>: ManagedQuery {
    /// The key.
    public let queryKey: QueryKey
    /// The cache identity of the key (W2-14).
    public let queryHash: String
    /// The current state; every write is delivered to observers.
    public private(set) var state: QueryState<T>

    @ObservationIgnored var options: ResolvedQueryOptions<T>
    @ObservationIgnored private let clock: any QueryClock
    @ObservationIgnored private let focusManager: FocusManager
    @ObservationIgnored private let onlineManager: OnlineManager
    @ObservationIgnored weak var cache: QueryCache?
    @ObservationIgnored private var observers: [ObjectIdentifier: any QueryObserverHandle] = [:]
    @ObservationIgnored private var observerOrder: [ObjectIdentifier] = []
    @ObservationIgnored private var currentFetch: (id: Int, task: Task<T, any Error>)?
    @ObservationIgnored private var fetchCounter = 0
    @ObservationIgnored private var replacements: [Int: Task<T, any Error>] = [:]
    @ObservationIgnored private var revertState: QueryState<T>?
    /// D25: data handed to callers of a fetch that was cancelled with revert, by fetch id.
    @ObservationIgnored private var cancelledResults: [Int: T] = [:]
    /// D20: the last observer left during the running fetch, so it starts no further retry.
    @ObservationIgnored private var retryStopped = false
    @ObservationIgnored private var gcTask: Task<Void, Never>?
    @ObservationIgnored private let pauseGate = SuspensionGate()
    /// Bumped whenever a new data instance is stored; not when structural sharing keeps the old one (W2-13).
    /// `select` is memoised per generation (W2-04).
    @ObservationIgnored private(set) var dataGeneration = 0
    /// W5-02: set on a query created by `hydrate` (its hydrate defaults) until it is built with a data type;
    /// while set, a `build` with another data type re-types it.
    @ObservationIgnored var hydrationDefaults: QueryDefaults?

    init(
        options: ResolvedQueryOptions<T>, clock: any QueryClock, focusManager: FocusManager,
        onlineManager: OnlineManager, cache: QueryCache, state: QueryState<T>? = nil
    ) {
        self.queryKey = options.queryKey
        self.queryHash = options.queryHash
        self.options = options
        self.clock = clock
        self.focusManager = focusManager
        self.onlineManager = onlineManager
        self.cache = cache
        self.state = state ?? Self.initialState(options: options, now: clock.now())
    }

    /// W2-02: function forms of `initialData` / `initialDataUpdatedAt` run here, once per use.
    static func initialState(options: ResolvedQueryOptions<T>, now: Int64) -> QueryState<T> {
        var state = QueryState<T>()
        if let initial = options.initialData?.resolve() {
            state.data = initial
            state.dataUpdatedAt = options.initialDataUpdatedAt?.resolve() ?? now
            state.status = .success
        }
        return state
    }

    /// The `meta` of the latest options (W2-06).
    public var meta: QueryMeta? { options.meta }

    // MARK: AnyQuery

    /// Number of subscribed observers.
    public var observerCount: Int { observers.count }
    /// True with at least one observer.
    public var isActive: Bool { !observers.isEmpty }
    /// The query status.
    public var status: QueryStatus { state.status }
    /// The fetch status.
    public var fetchStatus: FetchStatus { state.fetchStatus }
    /// True after invalidation until the next data write.
    public var isInvalidated: Bool { state.isInvalidated }
    /// Clock time (ms) of the last data write.
    public var dataUpdatedAt: Int64 { state.dataUpdatedAt }

    /// True when stale for any enabled observer. With no observers: no data or invalidated (D32).
    public var isStale: Bool {
        if observers.isEmpty { return state.data == nil || state.isInvalidated }
        return observers.values.contains { $0.isResultStale }
    }

    /// True when there is no data, the query is invalidated, or the data is at least `staleTime` old.
    /// `.static`: stale only without data (invalidation is ignored, W2-01).
    public func isStale(staleTime: StaleTime) -> Bool {
        guard state.data != nil else { return true }
        guard case .duration(let duration) = staleTime else { return false }
        if state.isInvalidated { return true }
        guard let ms = duration.milliseconds else { return false }
        return clock.now() - state.dataUpdatedAt >= ms
    }

    /// Milliseconds until the data becomes stale by time, or nil when it never does (or already is).
    func timeUntilStale(staleTime: StaleTime) -> Int64? {
        guard state.data != nil, !state.isInvalidated, case .duration(let duration) = staleTime,
              let ms = duration.milliseconds else { return nil }
        let left = state.dataUpdatedAt + ms - clock.now()
        return left > 0 ? left : nil
    }

    /// W2-01: bulk refetches skip a query that has data, no error, and an observer with `staleTime: .static`.
    var isStatic: Bool {
        guard state.data != nil, state.status != .error else { return false }
        return observers.values.contains { $0.isStaticObserver }
    }

    /// Skipped by bulk refetches: every observer is disabled, or (with no observer) there is no query
    /// function or the query never fetched (D24).
    var isDisabled: Bool {
        if !observers.isEmpty { return !observers.values.contains { $0.isEnabled } }
        return options.fetchFn == nil || state.dataUpdateCount + state.errorUpdateCount == 0
    }

    /// True while a garbage-collection timer is scheduled.
    var hasGcTimer: Bool { gcTask != nil }

    /// Whether a first attempt can start (`offlineFirst` and `always` start offline).
    func canFetch(networkMode: NetworkMode) -> Bool {
        networkMode != .online || onlineManager.isOnline
    }

    /// W2-07/W2-08: a retry continues only while focused and (unless `.always`) online.
    private func canContinue(networkMode: NetworkMode) -> Bool {
        focusManager.isFocused && (networkMode == .always || onlineManager.isOnline)
    }

    // MARK: Observers

    func addObserver(_ observer: any QueryObserverHandle) {
        let id = ObjectIdentifier(observer)
        let isNew = observers[id] == nil
        if isNew { observerOrder.append(id) }
        observers[id] = observer
        retryStopped = false
        gcTask?.cancel()
        gcTask = nil
        if isNew { cache?.notify(QueryCacheEvent(kind: .observerAdded, query: self, observer: observer)) }
    }

    func removeObserver(_ observer: any QueryObserverHandle) {
        let id = ObjectIdentifier(observer)
        guard observers.removeValue(forKey: id) != nil else { return }
        observerOrder.removeAll { $0 == id }
        cache?.notify(QueryCacheEvent(kind: .observerRemoved, query: self, observer: observer))
        guard observers.isEmpty else { return }
        if currentFetch != nil {
            // D20: the running attempt finishes but starts no retry; opt-in cancels it (B16 revert).
            if observer.cancelsOnUnsubscribe {
                cancelFetch(silently: false)
            } else {
                retryStopped = true
            }
        }
        scheduleGc()
    }

    /// Adopts new options, keeping the largest `gcTime` seen (D07).
    func setOptions(_ newOptions: ResolvedQueryOptions<T>) {
        var merged = newOptions
        merged.gcTime = max(newOptions.gcTime, options.gcTime)
        options = merged
    }

    private var orderedObservers: [any QueryObserverHandle] {
        observerOrder.compactMap { observers[$0] }
    }

    /// Writes the state and tells observers, then the cache (one notify batch, W3-12).
    /// `beforeNotify` runs after the write, before anyone is told (W3-03 cache callbacks).
    private func setState(_ newState: QueryState<T>, _ action: QueryAction, beforeNotify: (() -> Void)? = nil) {
        let write = {
            self.state = newState
            beforeNotify?()
            for observer in self.orderedObservers { observer.queryDidUpdate() }
            self.cache?.notify(QueryCacheEvent(kind: .updated(action), query: self))
        }
        if let notifyManager = cache?.notifyManager { notifyManager.batch(write) } else { write() }
    }

    // MARK: Fetch

    /// Starts a fetch (or joins the running one) and returns its task.
    @discardableResult
    func fetch(
        options newOptions: ResolvedQueryOptions<T>? = nil,
        cancelRefetch: Bool = false,
        direction: FetchDirection? = nil
    ) -> Task<T, any Error> {
        if let newOptions { setOptions(newOptions) }
        var replaced: Int?
        if let running = currentFetch {
            if cancelRefetch {
                replaced = running.id
                cancelFetch(silently: true)
            } else {
                return running.task
            }
        }
        let fetchFn = options.fetchFn ?? { context in throw QueryError.missingQueryFunction(context.queryKey) }
        fetchCounter += 1
        let id = fetchCounter
        retryStopped = false
        if revertState == nil { revertState = state }
        let opts = options
        var newState = state
        newState.fetchStatus = canFetch(networkMode: opts.networkMode) ? .fetching : .paused
        newState.failureCount = 0
        newState.failureReason = nil
        if newState.data == nil {
            newState.status = .pending
            newState.error = nil
        }
        newState.fetchDirection = direction
        setState(newState, .fetch)
        let client = cache?.client
        let context = client.map {
            FetchContext(queryKey: queryKey, queryHash: queryHash, client: $0, meta: opts.meta, data: state.data, direction: direction)
        }
        let clock = self.clock
        let task = Task { [self] () async throws -> T in
            do {
                guard let context else { throw CancellationError() }
                let value = try await RetryRunner.run(
                    retry: opts.retry,
                    retryDelay: opts.retryDelay,
                    clock: clock,
                    waitIfPaused: { isRetry in try await self.waitIfPaused(id: id, isRetry: isRetry) },
                    onFailure: { count, error in self.recordFailure(id: id, count: count, error: error) },
                    retryStopped: { self.currentFetch?.id == id && self.retryStopped },
                    attempt: { try await fetchFn(context) }
                )
                try Task.checkCancellation()
                guard currentFetch?.id == id else { throw CancellationError() }
                // W2-13: a throwing custom structural sharing fails the fetch.
                let shared = try opts.structuralSharing.apply(old: state.data, new: value)
                if !shared.kept { dataGeneration += 1 }
                finishSuccess(shared.data)
                return shared.data
            } catch {
                if currentFetch?.id == id {
                    if error is CancellationError || Task.isCancelled {
                        revert()
                        throw CancellationError()
                    }
                    finishError(error)
                    throw error
                }
                if let data = cancelledResults.removeValue(forKey: id) {
                    return data
                }
                if let replacement = replacements.removeValue(forKey: id) {
                    return try await replacement.value
                }
                throw CancellationError()
            }
        }
        currentFetch = (id, task)
        if let replaced { replacements[replaced] = task }
        return task
    }

    private func waitIfPaused(id: Int, isRetry: Bool) async throws {
        func canRun() -> Bool {
            isRetry ? canContinue(networkMode: options.networkMode) : canFetch(networkMode: options.networkMode)
        }
        while !canRun() {
            if currentFetch?.id == id, state.fetchStatus != .paused {
                var s = state
                s.fetchStatus = .paused
                setState(s, .pause)
            }
            try await pauseGate.wait()
        }
        if currentFetch?.id == id, state.fetchStatus != .fetching {
            var s = state
            s.fetchStatus = .fetching
            setState(s, .continue)
        }
    }

    private func recordFailure(id: Int, count: Int, error: any Error) {
        guard currentFetch?.id == id else { return }
        var s = state
        s.failureCount = count
        s.failureReason = error
        setState(s, .failed)
    }

    private func finishSuccess(_ value: T) {
        currentFetch = nil
        revertState = nil
        var s = state
        s.data = value
        s.dataUpdatedAt = clock.now()
        s.error = nil
        s.status = .success
        s.fetchStatus = .idle
        s.isInvalidated = false
        s.failureCount = 0
        s.failureReason = nil
        s.fetchDirection = nil
        s.dataUpdateCount += 1
        // W3-03: the cache callbacks run once, after the write and before observers are told; the fetch is
        // already over, so a callback may start a new one.
        setState(s, .success) { [self] in
            guard let config = cache?.config else { return }
            config.onSuccess?(value, self)
            config.onSettled?(value, nil, self)
        }
        if observers.isEmpty { scheduleGc() }
    }

    private func finishError(_ error: any Error) {
        currentFetch = nil
        revertState = nil
        var s = state
        s.error = error
        s.errorUpdatedAt = clock.now()
        s.status = .error
        s.fetchStatus = .idle
        s.failureReason = error
        s.errorUpdateCount += 1
        // D28: a failed fetch makes any kept data stale, so the next trigger refetches it.
        s.isInvalidated = true
        setState(s, .error) { [self] in
            guard let config = cache?.config else { return }
            config.onError?(error, self)
            config.onSettled?(nil, error, self)
        }
        if observers.isEmpty { scheduleGc() }
    }

    private func revert() {
        currentFetch = nil
        var s = state
        if let revert = revertState, revert.dataUpdateCount == state.dataUpdateCount, revert.data != nil {
            s = revert
        } else {
            s.failureCount = 0
            s.failureReason = nil
        }
        revertState = nil
        s.fetchStatus = .idle
        setState(s, .setState)
        if observers.isEmpty { scheduleGc() }
    }

    /// W3-09: `revert = false` keeps the state as it is now and only ends the fetch (`idle`).
    private func cancelFetch(silently: Bool, revert shouldRevert: Bool = true) {
        guard let running = currentFetch else { return }
        if silently {
            currentFetch = nil
            running.task.cancel()
        } else {
            running.task.cancel()
            if shouldRevert {
                revert()
            } else {
                currentFetch = nil
                revertState = nil
                var s = state
                s.fetchStatus = .idle
                setState(s, .setState)
                if observers.isEmpty { scheduleGc() }
            }
            // D25: a caller of the cancelled fetch gets the data the query keeps, if any.
            if let data = state.data { cancelledResults[running.id] = data }
        }
    }

    // MARK: Writes

    /// A manual write (`setQueryData`). Structural sharing applies (W2-13); a throwing custom function keeps `data`.
    func setData(_ data: T, updatedAt: Int64? = nil) {
        var s = state
        let shared = (try? options.structuralSharing.apply(old: state.data, new: data)) ?? (data: data, kept: false)
        if !shared.kept { dataGeneration += 1 }
        s.data = shared.data
        s.dataUpdatedAt = updatedAt ?? clock.now()
        s.status = .success
        s.error = nil
        s.isInvalidated = false
        s.dataUpdateCount += 1
        setState(s, .success)
    }

    /// W5-02: writes a hydrated state; the running fetch (and its `fetchStatus`) is kept.
    func hydrate(_ newState: QueryState<T>) {
        var s = newState
        s.fetchStatus = state.fetchStatus
        dataGeneration += 1
        setState(s, .setState)
    }

    /// D11: `initialData` fills a query that has no data, even while a fetch is running.
    func fillInitialData(from options: ResolvedQueryOptions<T>) {
        guard state.data == nil, let initial = options.initialData?.resolve() else { return }
        dataGeneration += 1
        var s = state
        s.data = initial
        s.dataUpdatedAt = options.initialDataUpdatedAt?.resolve() ?? clock.now()
        s.status = .success
        s.error = nil
        setState(s, .setState)
    }

    /// W6-03: a `reset` stream refetch puts the data back to `initialData` (or none, `pending`) while the
    /// fetch keeps running; the error is cleared.
    func resetDataForStream() {
        let initial = Self.initialState(options: options, now: clock.now())
        dataGeneration += 1
        var s = state
        s.data = initial.data
        s.dataUpdatedAt = initial.dataUpdatedAt
        s.status = initial.status
        s.error = nil
        setState(s, .setState)
    }

    func invalidate() {
        guard !state.isInvalidated else { return }
        var s = state
        s.isInvalidated = true
        setState(s, .invalidate)
    }

    /// Starts a refetch; the returned task gives the fetch error (nil on success or cancellation).
    func startRefetch(cancelRefetch: Bool) -> Task<(any Error)?, Never> {
        let task = fetch(cancelRefetch: cancelRefetch)
        return Task {
            do {
                _ = try await task.value
                return nil
            } catch is CancellationError {
                return nil
            } catch {
                return error
            }
        }
    }

    func cancel(revert: Bool) {
        cancelFetch(silently: false, revert: revert)
    }

    func reset() {
        cancelFetch(silently: true)
        revertState = nil
        dataGeneration += 1
        setState(Self.initialState(options: options, now: clock.now()), .setState)
    }

    func destroy() {
        gcTask?.cancel()
        gcTask = nil
        cancelFetch(silently: true)
        revertState = nil
        for observer in orderedObservers { observer.queryWasRemoved() }
    }

    func onFocus() {
        pauseGate.resumeAll()
        if observers.values.contains(where: { $0.wantsFocusRefetch }) {
            fetch()
        }
    }

    func onOnline() {
        pauseGate.resumeAll()
        if observers.values.contains(where: { $0.wantsReconnectRefetch }) {
            fetch()
        }
    }

    // MARK: Garbage collection

    func scheduleGc() {
        gcTask?.cancel()
        gcTask = nil
        guard observers.isEmpty, let ms = options.gcTime.milliseconds else { return }
        let clock = self.clock
        gcTask = Task { [weak self] in
            do { try await clock.sleepHousekeeping(milliseconds: ms) } catch { return }
            // cancel() can't stop a timer that already woke; a newer timer owns gcTask then.
            guard let self, !Task.isCancelled else { return }
            self.optionalRemove()
        }
    }

    private func optionalRemove() {
        guard observers.isEmpty, state.fetchStatus == .idle else { return }
        cache?.remove(self)
    }
}
