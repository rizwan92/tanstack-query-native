import Foundation
import Observation

/// A read-only, type-erased view of a cached query (used by filters and predicates).
@MainActor
public protocol AnyQuery: AnyObject {
    /// The query key.
    var queryKey: QueryKey { get }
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
    func invalidate()
    func startRefetch(cancelRefetch: Bool) -> Task<Void, Never>
    func cancel()
    func reset()
    func destroy()
    func onFocus()
    func onOnline()
}

/// Internal: what a query needs from its observers.
@MainActor
protocol QueryObserverHandle: AnyObject {
    var isEnabled: Bool { get }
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
    /// The current state; every write is delivered to observers.
    public private(set) var state: QueryState<T>

    @ObservationIgnored var options: ResolvedQueryOptions<T>
    @ObservationIgnored private let clock: any QueryClock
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

    init(options: ResolvedQueryOptions<T>, clock: any QueryClock, onlineManager: OnlineManager, cache: QueryCache) {
        self.queryKey = options.queryKey
        self.options = options
        self.clock = clock
        self.onlineManager = onlineManager
        self.cache = cache
        self.state = Self.initialState(options: options, now: clock.now())
    }

    static func initialState(options: ResolvedQueryOptions<T>, now: Int64) -> QueryState<T> {
        var state = QueryState<T>()
        if let initial = options.initialData {
            state.data = initial
            state.dataUpdatedAt = options.initialDataUpdatedAt ?? now
            state.status = .success
        }
        return state
    }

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
    public func isStale(staleTime: QueryDuration) -> Bool {
        guard state.data != nil, !state.isInvalidated else { return true }
        guard let ms = staleTime.milliseconds else { return false }
        return clock.now() - state.dataUpdatedAt >= ms
    }

    /// Skipped by bulk refetches: every observer is disabled, or (with no observer) there is no query
    /// function or the query never fetched (D24).
    var isDisabled: Bool {
        if !observers.isEmpty { return !observers.values.contains { $0.isEnabled } }
        return options.fetchFn == nil || state.dataUpdateCount + state.errorUpdateCount == 0
    }

    /// True while a garbage-collection timer is scheduled.
    var hasGcTimer: Bool { gcTask != nil }

    func canFetch(networkMode: NetworkMode) -> Bool {
        networkMode == .always || onlineManager.isOnline
    }

    // MARK: Observers

    func addObserver(_ observer: any QueryObserverHandle) {
        let id = ObjectIdentifier(observer)
        if observers[id] == nil { observerOrder.append(id) }
        observers[id] = observer
        retryStopped = false
        gcTask?.cancel()
        gcTask = nil
    }

    func removeObserver(_ observer: any QueryObserverHandle) {
        let id = ObjectIdentifier(observer)
        guard observers.removeValue(forKey: id) != nil else { return }
        observerOrder.removeAll { $0 == id }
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

    private func setState(_ newState: QueryState<T>) {
        state = newState
        for observer in orderedObservers { observer.queryDidUpdate() }
        cache?.notify()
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
        setState(newState)
        let context = FetchContext(queryKey: queryKey, data: state.data, direction: direction)
        let clock = self.clock
        let task = Task { [self] () async throws -> T in
            do {
                let value = try await RetryRunner.run(
                    retry: opts.retry,
                    retryDelay: opts.retryDelay,
                    clock: clock,
                    waitIfPaused: { try await self.waitIfPaused(id: id) },
                    onFailure: { count, error in self.recordFailure(id: id, count: count, error: error) },
                    retryStopped: { self.currentFetch?.id == id && self.retryStopped },
                    attempt: { try await fetchFn(context) }
                )
                try Task.checkCancellation()
                guard currentFetch?.id == id else { throw CancellationError() }
                finishSuccess(value)
                return value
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

    private func waitIfPaused(id: Int) async throws {
        while !canFetch(networkMode: options.networkMode) {
            if currentFetch?.id == id, state.fetchStatus != .paused {
                var s = state
                s.fetchStatus = .paused
                setState(s)
            }
            try await pauseGate.wait()
        }
        if currentFetch?.id == id, state.fetchStatus != .fetching {
            var s = state
            s.fetchStatus = .fetching
            setState(s)
        }
    }

    private func recordFailure(id: Int, count: Int, error: any Error) {
        guard currentFetch?.id == id else { return }
        var s = state
        s.failureCount = count
        s.failureReason = error
        setState(s)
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
        setState(s)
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
        setState(s)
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
        setState(s)
        if observers.isEmpty { scheduleGc() }
    }

    private func cancelFetch(silently: Bool) {
        guard let running = currentFetch else { return }
        if silently {
            currentFetch = nil
            running.task.cancel()
        } else {
            running.task.cancel()
            revert()
            // D25: a caller of the cancelled fetch gets the data the query keeps, if any.
            if let data = state.data { cancelledResults[running.id] = data }
        }
    }

    // MARK: Writes

    func setData(_ data: T, updatedAt: Int64? = nil) {
        var s = state
        s.data = data
        s.dataUpdatedAt = updatedAt ?? clock.now()
        s.status = .success
        s.error = nil
        s.isInvalidated = false
        s.dataUpdateCount += 1
        setState(s)
    }

    /// D11: `initialData` fills a query that has no data, even while a fetch is running.
    func fillInitialData(from options: ResolvedQueryOptions<T>) {
        guard let initial = options.initialData, state.data == nil else { return }
        var s = state
        s.data = initial
        s.dataUpdatedAt = options.initialDataUpdatedAt ?? clock.now()
        s.status = .success
        s.error = nil
        setState(s)
    }

    func invalidate() {
        guard !state.isInvalidated else { return }
        var s = state
        s.isInvalidated = true
        setState(s)
    }

    func startRefetch(cancelRefetch: Bool) -> Task<Void, Never> {
        let task = fetch(cancelRefetch: cancelRefetch)
        return Task { _ = try? await task.value }
    }

    func cancel() {
        cancelFetch(silently: false)
    }

    func reset() {
        cancelFetch(silently: true)
        revertState = nil
        setState(Self.initialState(options: options, now: clock.now()))
    }

    func destroy() {
        gcTask?.cancel()
        gcTask = nil
        cancelFetch(silently: true)
        revertState = nil
        for observer in orderedObservers { observer.queryWasRemoved() }
    }

    func onFocus() {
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
            do { try await clock.sleep(milliseconds: ms) } catch { return }
            self?.optionalRemove()
        }
    }

    private func optionalRemove() {
        guard observers.isEmpty, state.fetchStatus == .idle else { return }
        cache?.remove(self)
    }
}
