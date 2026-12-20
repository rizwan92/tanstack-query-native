import Foundation
import Observation

/// The status of a mutation.
public enum MutationStatus: Sendable, Hashable {
    /// Not started (or reset).
    case idle
    /// Running, or waiting (`isPaused`).
    case pending
    /// Finished with data.
    case success
    /// Finished with an error.
    case error
}

/// The state of one mutation run.
public struct MutationState<Data: Sendable, Variables: Sendable, Context: Sendable>: Sendable {
    /// `idle`, `pending`, `success`, `error`.
    public var status: MutationStatus = .idle
    /// The data of a successful run.
    public var data: Data?
    /// The error of a failed run.
    public var error: (any Error)?
    /// The variables of the run.
    public var variables: Variables?
    /// The value returned by `onMutate`.
    public var context: Context?
    /// Failed attempts so far.
    public var failureCount: Int = 0
    /// Error of the last failed attempt.
    public var failureReason: (any Error)?
    /// True while waiting for the network or for an earlier mutation of the same scope.
    public var isPaused: Bool = false
    /// Clock time (ms) the run started; 0 if idle.
    public var submittedAt: Int64 = 0

    /// Creates an idle state.
    public init() {}

    /// `status == .idle`.
    public var isIdle: Bool { status == .idle }
    /// `status == .pending`.
    public var isPending: Bool { status == .pending }
    /// `status == .success`.
    public var isSuccess: Bool { status == .success }
    /// `status == .error`.
    public var isError: Bool { status == .error }
}

/// Untyped mutation options used as defaults (client-wide or by mutation-key prefix). `nil` = not set.
public struct MutationDefaults: Sendable {
    /// A default mutation function; it receives the variables and must return the mutation's data type.
    public var mutationFn: (@Sendable (any Sendable) async throws -> any Sendable)?
    /// See `MutationOptions.retry`.
    public var retry: RetryPolicy?
    /// See `MutationOptions.retryDelay`.
    public var retryDelay: RetryDelay?
    /// See `MutationOptions.networkMode`.
    public var networkMode: NetworkMode?
    /// See `MutationOptions.gcTime`.
    public var gcTime: QueryDuration?

    /// Creates mutation defaults; every field is optional.
    public init(
        mutationFn: (@Sendable (any Sendable) async throws -> any Sendable)? = nil,
        retry: RetryPolicy? = nil,
        retryDelay: RetryDelay? = nil,
        networkMode: NetworkMode? = nil,
        gcTime: QueryDuration? = nil
    ) {
        self.mutationFn = mutationFn
        self.retry = retry
        self.retryDelay = retryDelay
        self.networkMode = networkMode
        self.gcTime = gcTime
    }
}

/// Options for a mutation (a write to the server). Hooks run on the main actor and may be `async`.
public struct MutationOptions<Data: Sendable, Variables: Sendable, Context: Sendable>: Sendable {
    /// Optional key, used by `setMutationDefaults` and `MutationFilters`.
    public var mutationKey: QueryKey?
    /// The write. Runs off the main actor. May come from defaults instead.
    public var mutationFn: (@Sendable (Variables) async throws -> Data)?
    /// Runs before the function; its return value becomes `context` (optimistic update).
    public var onMutate: (@MainActor @Sendable (Variables) async throws -> Context)?
    /// Runs after success, before the mutation reports `success`. Throwing sends the mutation down the error path.
    public var onSuccess: (@MainActor @Sendable (Data, Variables, Context?) async throws -> Void)?
    /// Runs after failure (rollback with `context`).
    public var onError: (@MainActor @Sendable (any Error, Variables, Context?) async throws -> Void)?
    /// Runs after `onSuccess` or `onError`. Throwing after success sends the mutation down the error path.
    public var onSettled: (@MainActor @Sendable (Data?, (any Error)?, Variables, Context?) async throws -> Void)?
    /// Retries. Default 0.
    public var retry: RetryPolicy?
    /// Wait before each retry. Default exponential.
    public var retryDelay: RetryDelay?
    /// `.online` (default): waits paused while offline.
    public var networkMode: NetworkMode?
    /// Mutations with the same scope id run one at a time, in call order.
    public var scope: String?
    /// How long a finished, unobserved mutation stays in the cache. Default 5 minutes.
    public var gcTime: QueryDuration?

    /// Creates mutation options.
    public init(
        mutationKey: QueryKey? = nil,
        mutationFn: (@Sendable (Variables) async throws -> Data)? = nil,
        onMutate: (@MainActor @Sendable (Variables) async throws -> Context)? = nil,
        onSuccess: (@MainActor @Sendable (Data, Variables, Context?) async throws -> Void)? = nil,
        onError: (@MainActor @Sendable (any Error, Variables, Context?) async throws -> Void)? = nil,
        onSettled: (@MainActor @Sendable (Data?, (any Error)?, Variables, Context?) async throws -> Void)? = nil,
        retry: RetryPolicy? = nil,
        retryDelay: RetryDelay? = nil,
        networkMode: NetworkMode? = nil,
        scope: String? = nil,
        gcTime: QueryDuration? = nil
    ) {
        self.mutationKey = mutationKey
        self.mutationFn = mutationFn
        self.onMutate = onMutate
        self.onSuccess = onSuccess
        self.onError = onError
        self.onSettled = onSettled
        self.retry = retry
        self.retryDelay = retryDelay
        self.networkMode = networkMode
        self.scope = scope
        self.gcTime = gcTime
    }
}

extension MutationOptions where Context == Void {
    /// Creates mutation options without `onMutate` (no context).
    public init(
        mutationKey: QueryKey? = nil,
        mutationFn: (@Sendable (Variables) async throws -> Data)? = nil,
        onSuccess: (@MainActor @Sendable (Data, Variables, Context?) async throws -> Void)? = nil,
        onError: (@MainActor @Sendable (any Error, Variables, Context?) async throws -> Void)? = nil,
        onSettled: (@MainActor @Sendable (Data?, (any Error)?, Variables, Context?) async throws -> Void)? = nil,
        retry: RetryPolicy? = nil,
        retryDelay: RetryDelay? = nil,
        networkMode: NetworkMode? = nil,
        scope: String? = nil,
        gcTime: QueryDuration? = nil
    ) {
        self.init(
            mutationKey: mutationKey, mutationFn: mutationFn, onMutate: nil, onSuccess: onSuccess,
            onError: onError, onSettled: onSettled, retry: retry, retryDelay: retryDelay,
            networkMode: networkMode, scope: scope, gcTime: gcTime
        )
    }
}

/// Internal: mutation options after applying defaults.
struct ResolvedMutationOptions<Data: Sendable, Variables: Sendable, Context: Sendable>: Sendable {
    var options: MutationOptions<Data, Variables, Context>
    var mutationFn: (@Sendable (Variables) async throws -> Data)?
    var retry: RetryPolicy
    var retryDelay: RetryDelay
    var networkMode: NetworkMode
    var gcTime: QueryDuration
}

/// A read-only, type-erased view of a cached mutation.
@MainActor
public protocol AnyMutation: AnyObject {
    /// Unique id within the client.
    var mutationID: Int { get }
    /// The mutation key, if any.
    var mutationKey: QueryKey? { get }
    /// The scope id, if any.
    var scope: String? { get }
    /// The status.
    var status: MutationStatus { get }
    /// True while waiting for the network or its scope.
    var isPaused: Bool { get }
}

@MainActor
protocol ManagedMutation: AnyMutation {
    func wake(force: Bool)
    func waitUntilSettled() async
    func destroy()
}

/// Selects mutations. All given conditions must hold.
public struct MutationFilters: Sendable {
    /// Mutation key prefix (or exact with `exact`).
    public var mutationKey: QueryKey?
    /// Match only the equal key.
    public var exact: Bool
    /// Match only this status.
    public var status: MutationStatus?
    /// Your own condition.
    public var predicate: (@MainActor @Sendable (any AnyMutation) -> Bool)?

    /// Creates filters; with no arguments they match every mutation.
    public init(
        mutationKey: QueryKey? = nil,
        exact: Bool = false,
        status: MutationStatus? = nil,
        predicate: (@MainActor @Sendable (any AnyMutation) -> Bool)? = nil
    ) {
        self.mutationKey = mutationKey
        self.exact = exact
        self.status = status
        self.predicate = predicate
    }

    /// True when `mutation` meets every condition.
    @MainActor
    public func matches(_ mutation: any AnyMutation) -> Bool {
        if let key = mutationKey {
            guard let own = mutation.mutationKey else { return false }
            if exact ? own != key : !own.starts(with: key) { return false }
        }
        if let status, mutation.status != status { return false }
        if let predicate, !predicate(mutation) { return false }
        return true
    }
}

/// One mutation run in the cache.
@MainActor
@Observable
public final class CachedMutation<Data: Sendable, Variables: Sendable, Context: Sendable>: ManagedMutation {
    /// Unique id within the client.
    public let mutationID: Int
    /// The current state.
    public private(set) var state = MutationState<Data, Variables, Context>()

    @ObservationIgnored private(set) var resolved: ResolvedMutationOptions<Data, Variables, Context>
    @ObservationIgnored weak var cache: MutationCache?
    @ObservationIgnored private let clock: any QueryClock
    @ObservationIgnored private let onlineManager: OnlineManager
    @ObservationIgnored private let listeners = ListenerSet<Void>()
    @ObservationIgnored private let gate = SuspensionGate()
    @ObservationIgnored private let settleGate = SuspensionGate()
    @ObservationIgnored private var forceRun = false
    @ObservationIgnored private var isSettled = false
    @ObservationIgnored private var gcTask: Task<Void, Never>?
    @ObservationIgnored var observerCount = 0 {
        didSet { observerCount > 0 ? cancelGc() : scheduleGcIfSettled() }
    }

    init(
        id: Int, resolved: ResolvedMutationOptions<Data, Variables, Context>, clock: any QueryClock,
        onlineManager: OnlineManager, cache: MutationCache
    ) {
        self.mutationID = id
        self.resolved = resolved
        self.clock = clock
        self.onlineManager = onlineManager
        self.cache = cache
    }

    /// The mutation key, if any.
    public var mutationKey: QueryKey? { resolved.options.mutationKey }
    /// The scope id, if any.
    public var scope: String? { resolved.options.scope }
    /// The status.
    public var status: MutationStatus { state.status }
    /// True while waiting.
    public var isPaused: Bool { state.isPaused }

    func addListener(_ listener: @escaping @MainActor () -> Void) -> Int {
        listeners.add { _ in listener() }
    }

    func removeListener(_ id: Int) {
        listeners.remove(id)
    }

    private func setState(_ newState: MutationState<Data, Variables, Context>) {
        state = newState
        listeners.emit(())
        cache?.notify()
    }

    private var canRun: Bool {
        let networkOK = resolved.networkMode == .always || onlineManager.isOnline || forceRun
        return networkOK && (cache?.isFirstInScope(self) ?? true)
    }

    /// D22: a running mutation uses the hooks of the latest options its observer was given.
    func updateHooks(from options: MutationOptions<Data, Variables, Context>) {
        resolved.options.onMutate = options.onMutate
        resolved.options.onSuccess = options.onSuccess
        resolved.options.onError = options.onError
        resolved.options.onSettled = options.onSettled
    }

    /// Puts the mutation in `pending` at once (called synchronously by `mutate`), before any scheduling.
    func begin(_ variables: Variables) {
        guard state.status == .idle else { return }
        var start = MutationState<Data, Variables, Context>()
        start.status = .pending
        start.variables = variables
        start.submittedAt = clock.now()
        start.isPaused = !canRun
        setState(start)
    }

    /// Runs the mutation: `onMutate` → function (with retries, pausing) → `onSuccess`/`onError` → `onSettled`.
    func execute(_ variables: Variables) async throws -> Data {
        begin(variables)
        var context: Context?
        do {
            if let onMutate = resolved.options.onMutate {
                let value = try await onMutate(variables)
                context = value
                var s = state
                s.context = value
                setState(s)
            }
            guard let fn = resolved.mutationFn else {
                throw QueryError.missingMutationFunction(resolved.options.mutationKey)
            }
            let data = try await RetryRunner.run(
                retry: resolved.retry,
                retryDelay: resolved.retryDelay,
                clock: clock,
                waitIfPaused: { try await self.waitUntilRunnable() },
                onFailure: { count, error in
                    var s = self.state
                    s.failureCount = count
                    s.failureReason = error
                    self.setState(s)
                },
                attempt: { try await fn(variables) }
            )
            try await resolved.options.onSuccess?(data, variables, context)
            try await resolved.options.onSettled?(data, nil, variables, context)
            var s = state
            s.status = .success
            s.data = data
            s.error = nil
            s.isPaused = false
            s.failureCount = 0
            s.failureReason = nil
            setState(s)
            finish()
            return data
        } catch {
            // D21: a throwing hook here keeps the mutation's error; the hook's error goes to the error handler.
            do { try await resolved.options.onError?(error, variables, context) } catch { cache?.report(error) }
            do { try await resolved.options.onSettled?(nil, error, variables, context) } catch { cache?.report(error) }
            var s = state
            s.status = .error
            s.error = error
            s.isPaused = false
            setState(s)
            finish()
            throw error
        }
    }

    private func waitUntilRunnable() async throws {
        while !canRun {
            if !state.isPaused {
                var s = state
                s.isPaused = true
                setState(s)
            }
            try await gate.wait()
        }
        if state.isPaused {
            var s = state
            s.isPaused = false
            setState(s)
        }
    }

    private func finish() {
        isSettled = true
        cache?.finished(self)
        settleGate.resumeAll()
        scheduleGcIfSettled()
    }

    func wake(force: Bool) {
        if force { forceRun = true }
        gate.resumeAll()
    }

    func waitUntilSettled() async {
        guard !isSettled else { return }
        try? await settleGate.wait()
    }

    func destroy() {
        cancelGc()
    }

    private func cancelGc() {
        gcTask?.cancel()
        gcTask = nil
    }

    private func scheduleGcIfSettled() {
        cancelGc()
        guard isSettled, observerCount == 0, let ms = resolved.gcTime.milliseconds else { return }
        let clock = self.clock
        gcTask = Task { [weak self] in
            do { try await clock.sleep(milliseconds: ms) } catch { return }
            guard let self, self.observerCount == 0 else { return }
            self.cache?.remove(self)
        }
    }
}

/// All mutations of a client.
@MainActor
@Observable
public final class MutationCache {
    private var entries: [any ManagedMutation] = []
    @ObservationIgnored private var scopeQueues: [String: [Int]] = [:]
    @ObservationIgnored private var nextID = 0
    @ObservationIgnored private let listeners = ListenerSet<Void>()
    @ObservationIgnored let clock: any QueryClock
    @ObservationIgnored let onlineManager: OnlineManager
    @ObservationIgnored var errorHandler: (@MainActor (any Error) -> Void)?

    init(clock: any QueryClock, onlineManager: OnlineManager) {
        self.clock = clock
        self.onlineManager = onlineManager
    }

    func report(_ error: any Error) {
        errorHandler?(error)
    }

    /// Every cached mutation, oldest first.
    public var mutations: [any AnyMutation] { entries }

    /// Calls `listener` after any mutation is added, removed or changed.
    public func subscribe(_ listener: @escaping @MainActor () -> Void) -> QuerySubscription {
        let id = listeners.add { _ in listener() }
        return QuerySubscription { [weak self] in self?.listeners.remove(id) }
    }

    func build<Data, Variables, Context>(
        _ resolved: ResolvedMutationOptions<Data, Variables, Context>
    ) -> CachedMutation<Data, Variables, Context> {
        nextID += 1
        let mutation = CachedMutation(
            id: nextID, resolved: resolved, clock: clock, onlineManager: onlineManager, cache: self
        )
        entries.append(mutation)
        if let scope = resolved.options.scope { scopeQueues[scope, default: []].append(nextID) }
        notify()
        return mutation
    }

    func isFirstInScope(_ mutation: any AnyMutation) -> Bool {
        guard let scope = mutation.scope, let first = scopeQueues[scope]?.first else { return true }
        return first == mutation.mutationID
    }

    func finished(_ mutation: any ManagedMutation) {
        guard let scope = mutation.scope else { return }
        scopeQueues[scope]?.removeAll { $0 == mutation.mutationID }
        if scopeQueues[scope]?.isEmpty == true { scopeQueues[scope] = nil }
        for other in entries where other.scope == scope { other.wake(force: false) }
    }

    func remove(_ mutation: any ManagedMutation) {
        entries.removeAll { $0 === mutation }
        mutation.destroy()
        notify()
    }

    func findAll(_ filters: MutationFilters) -> [any ManagedMutation] {
        entries.filter { filters.matches($0) }
    }

    func notify() {
        listeners.emit(())
    }

    /// On reconnect: wakes the paused mutations (at once) and returns a task that ends when they, and those
    /// queued behind them in a scope, have settled (D26).
    func resumePausedOnReconnect() -> Task<Void, Never> {
        let paused = entries.filter { $0.isPaused }
        for mutation in entries { mutation.wake(force: false) }
        return Task {
            for mutation in paused { await mutation.waitUntilSettled() }
        }
    }

    func resumePaused() async {
        let paused = entries.filter { $0.isPaused }
        for mutation in paused { mutation.wake(force: true) }
        for mutation in paused { await mutation.waitUntilSettled() }
    }

    func clear() {
        for mutation in entries { mutation.destroy() }
        entries.removeAll()
        notify()
    }
}
