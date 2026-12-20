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

    func remove(_ id: Int) {
        items.removeAll { $0.id == id }
    }

    func emit(_ value: Value) {
        for item in items { item.fn(value) }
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
