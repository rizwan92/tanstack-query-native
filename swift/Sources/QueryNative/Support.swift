import Foundation

/// A handle that ends a subscription when cancelled. Cancelling twice is safe.
public struct QuerySubscription: Sendable {
    private let onCancel: @MainActor @Sendable () -> Void

    /// Creates a subscription that runs `onCancel` when cancelled.
    public init(_ onCancel: @escaping @MainActor @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    /// Ends the subscription.
    @MainActor public func cancel() {
        onCancel()
    }
}

/// Errors raised by the library itself (never by your query or mutation functions).
public enum QueryError: Error, Sendable, CustomStringConvertible {
    /// No query function was given in the options or in the matching query defaults.
    case missingQueryFunction(QueryKey)
    /// No mutation function was given in the options or in the matching mutation defaults.
    case missingMutationFunction(QueryKey?)
    /// A function from `setQueryDefaults` / `setMutationDefaults` returned a value of another type.
    case typeMismatch(expected: String, actual: String)

    /// A readable description of the error.
    public var description: String {
        switch self {
        case .missingQueryFunction(let key): "No queryFn for query \(key)"
        case .missingMutationFunction(let key): "No mutationFn for mutation \(key.map { "\($0)" } ?? "(no key)")"
        case .typeMismatch(let expected, let actual): "Expected \(expected), got \(actual)"
        }
    }
}

/// An ordered list of main-actor listeners.
@MainActor
final class ListenerSet<Value> {
    private var items: [(id: Int, fn: @MainActor (Value) -> Void)] = []
    private var nextID = 0

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }

    func add(_ fn: @escaping @MainActor (Value) -> Void) -> Int {
        nextID += 1
        items.append((nextID, fn))
        return nextID
    }

    /// Removes the listener; false when it was not there.
    @discardableResult
    func remove(_ id: Int) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items.remove(at: index)
        return true
    }

    func emit(_ value: Value) {
        for item in items { item.fn(value) }
    }

    /// The listeners in subscription order (W3-12: each is scheduled through the notify manager).
    var functions: [@MainActor (Value) -> Void] { items.map(\.fn) }
}

/// A base class for things listeners subscribe to (W3-11). Subclasses override `onSubscribe` /
/// `onUnsubscribe` to start and stop their own work.
@MainActor
open class Subscribable<Value> {
    private let listenerSet = ListenerSet<Value>()

    /// Creates a subscribable with no listeners.
    public init() {}

    /// True while at least one listener is subscribed.
    public var hasListeners: Bool { !listenerSet.isEmpty }

    /// Number of subscribed listeners.
    public var listenerCount: Int { listenerSet.count }

    /// Adds `listener`; `onSubscribe()` runs after it is added. Cancel the returned subscription to remove it
    /// (`onUnsubscribe()` runs once, after it is removed).
    @discardableResult
    public func subscribe(_ listener: @escaping @MainActor (Value) -> Void) -> QuerySubscription {
        let id = listenerSet.add(listener)
        onSubscribe()
        return QuerySubscription { [weak self] in
            guard let self, self.listenerSet.remove(id) else { return }
            self.onUnsubscribe()
        }
    }

    /// Called after every `subscribe`. Default: nothing.
    open func onSubscribe() {}

    /// Called after every unsubscribe. Default: nothing.
    open func onUnsubscribe() {}

    /// Calls every listener with `value`, in subscription order.
    public func notifyListeners(_ value: Value) {
        listenerSet.emit(value)
    }
}

/// Batches notifications (W3-12, TanStack `notifyManager`). Inside `batch { }` every scheduled callback is
/// queued and delivered once, after the outermost block ends (also when it throws). The scheduler, the
/// notify function and the batch-notify function are replaceable.
///
/// Each `QueryClient` has one (`client.notifyManager`); observer listeners and cache events go through it.
/// The default scheduler runs the work at once, so outside a batch notifications are synchronous.
@MainActor
public final class NotifyManager {
    /// A notification callback.
    public typealias Callback = @MainActor () -> Void
    /// Runs one callback (default: calls it).
    public typealias NotifyFunction = @MainActor (_ callback: @escaping Callback) -> Void
    /// Runs one flush of queued callbacks (default: calls it), e.g. to wrap it in a UI transaction.
    public typealias BatchNotifyFunction = @MainActor (_ flush: @escaping Callback) -> Void
    /// Decides when scheduled work runs (default: at once).
    public typealias Scheduler = @MainActor (_ work: @escaping Callback) -> Void

    /// The default scheduler: runs the work at once.
    public static let defaultScheduler: Scheduler = { $0() }

    private var queue: [Callback] = []
    private var transactions = 0
    private var notifyFn: NotifyFunction = { $0() }
    private var batchNotifyFn: BatchNotifyFunction = { $0() }
    private var scheduleFn: Scheduler = NotifyManager.defaultScheduler

    /// Creates a notify manager with the default functions.
    public init() {}

    /// True while inside `batch { }`.
    public var isBatching: Bool { transactions > 0 }

    /// Runs `body`; callbacks scheduled inside it (also in nested batches) are delivered once, after the
    /// outermost batch ends, even when `body` throws.
    @discardableResult
    public func batch<R>(_ body: () throws -> R) rethrows -> R {
        transactions += 1
        defer {
            transactions -= 1
            if transactions == 0 { flush() }
        }
        return try body()
    }

    /// Delivers `callback` now through the scheduler, or after the running batch.
    public func schedule(_ callback: @escaping Callback) {
        if transactions > 0 {
            queue.append(callback)
        } else {
            let notify = notifyFn
            scheduleFn { notify(callback) }
        }
    }

    /// Wraps `fn` so each call is scheduled (and batched inside `batch { }`).
    public func batchCalls(_ fn: @escaping @MainActor () -> Void) -> @MainActor () -> Void {
        { [weak self] in
            guard let self else { return fn() }
            self.schedule(fn)
        }
    }

    /// Wraps `fn` so each call is scheduled with its argument (use a tuple for several arguments).
    public func batchCalls<Argument>(
        _ fn: @escaping @MainActor (Argument) -> Void
    ) -> @MainActor (Argument) -> Void {
        { [weak self] argument in
            guard let self else { return fn(argument) }
            self.schedule { fn(argument) }
        }
    }

    /// Replaces the function that runs each callback.
    public func setNotifyFunction(_ fn: @escaping NotifyFunction) {
        notifyFn = fn
    }

    /// Replaces the function that runs each flush of queued callbacks.
    public func setBatchNotifyFunction(_ fn: @escaping BatchNotifyFunction) {
        batchNotifyFn = fn
    }

    /// Replaces the scheduler.
    public func setScheduler(_ fn: @escaping Scheduler) {
        scheduleFn = fn
    }

    private func flush() {
        let callbacks = queue
        queue = []
        guard !callbacks.isEmpty else { return }
        let notify = notifyFn
        let batchNotify = batchNotifyFn
        scheduleFn {
            batchNotify {
                for callback in callbacks { notify(callback) }
            }
        }
    }
}

/// A main-actor suspension point: callers `wait()` until `resumeAll()`, or throw when cancelled.
@MainActor
final class SuspensionGate {
    private var waiters: [Int: CheckedContinuation<Void, any Error>] = [:]
    private var nextID = 0

    var count: Int { waiters.count }

    func wait() async throws {
        nextID += 1
        let id = nextID
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    func resumeAll() {
        let all = waiters
        waiters.removeAll()
        for continuation in all.values { continuation.resume() }
    }

    private func cancel(_ id: Int) {
        waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }
}

/// A one-shot main-actor result: the first `resume` wins; `wait()` returns it (also when it came first).
@MainActor
final class OnceContinuation {
    private var continuation: CheckedContinuation<Void, any Error>?
    private var outcome: Result<Void, any Error>?

    func resume(with result: Result<Void, any Error>) {
        guard outcome == nil else { return }
        outcome = result
        if let continuation {
            self.continuation = nil
            continuation.resume(with: result)
        }
    }

    func wait() async throws {
        if let outcome { return try outcome.get() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            if let outcome {
                continuation.resume(with: outcome)
            } else {
                self.continuation = continuation
            }
        }
    }
}

/// Retry loop shared by queries and mutations. `attempt` runs off the main actor. `waitIfPaused(isRetry)` runs
/// before each attempt: the first attempt waits only for the network mode, retries also wait for focus (W2-08).
@MainActor
enum RetryRunner {
    static func run<T: Sendable>(
        retry: RetryPolicy,
        retryDelay: RetryDelay,
        clock: any QueryClock,
        waitIfPaused: @MainActor (_ isRetry: Bool) async throws -> Void,
        onFailure: @MainActor (Int, any Error) -> Void,
        retryStopped: @MainActor () -> Bool = { false },
        attempt: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        var failures = 0
        while true {
            try Task.checkCancellation()
            try await waitIfPaused(failures > 0)
            do {
                return try await attempt()
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                failures += 1
                onFailure(failures, error)
                guard !retryStopped(), retry.shouldRetry(failureCount: failures - 1, error: error) else { throw error }
                let delay = retryDelay.milliseconds(attempt: failures - 1, error: error)
                if delay > 0 { try await clock.sleep(milliseconds: delay) }
                // D20: a retry stopped while waiting ends the fetch with the last error.
                if retryStopped() { throw error }
            }
        }
    }
}

/// Compares two values with `==` when the runtime type is `Equatable`; otherwise reports "different".
func dynamicEquals<T>(_ lhs: T?, _ rhs: T?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): return true
    case (nil, _), (_, nil): return false
    case let (l?, r?):
        guard let equatable = l as? any Equatable else { return false }
        return equatable.isEqual(toAny: r)
    }
}

extension Equatable {
    fileprivate func isEqual(toAny other: Any) -> Bool {
        guard let other = other as? Self else { return false }
        return self == other
    }
}
