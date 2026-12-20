import Foundation
import XCTest
@testable import QueryNative

struct TestError: Error, Equatable {
    let message: String
    init(_ message: String = "boom") { self.message = message }
}

/// A thread-safe value for query functions (which run off the main actor).
final class Box<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
    func update<R>(_ body: (inout Value) -> R) -> R { lock.withLock { body(&stored) } }
}

/// Counts calls from any thread.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    @discardableResult func increment() -> Int { lock.withLock { count += 1; return count } }
    func reset() { lock.withLock { count = 0 } }
}

/// A gate that query/mutation functions await until the test opens it. Cancellable.
final class Latch: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [Int: CheckedContinuation<Void, any Error>] = [:]
    private var cancelledEarly: Set<Int> = []
    private var nextID = 0

    var waiterCount: Int { lock.withLock { waiters.count } }

    func wait() async throws {
        let id: Int = lock.withLock { nextID += 1; return nextID }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let decision: Bool? = lock.withLock {
                    if isOpen { return true }
                    if cancelledEarly.remove(id) != nil { return false }
                    waiters[id] = continuation
                    return nil
                }
                if decision == true { continuation.resume() }
                if decision == false { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let continuation: CheckedContinuation<Void, any Error>? = lock.withLock {
                if let c = waiters.removeValue(forKey: id) { return c }
                cancelledEarly.insert(id)
                return nil
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    func open() {
        let all: [CheckedContinuation<Void, any Error>] = lock.withLock {
            isOpen = true
            let all = Array(waiters.values)
            waiters.removeAll()
            return all
        }
        all.forEach { $0.resume() }
    }
}

@MainActor
final class Recorder<Value> {
    var values: [Value] = []
    var last: Value? { values.last }
    var count: Int { values.count }
    func append(_ value: Value) { values.append(value) }
}

@MainActor
final class TestEnv {
    let clock = ManualQueryClock()
    let focus = FocusManager()
    let online = OnlineManager()
    let client: QueryClient

    /// Tests default to `retry: 0`; tests about retries set it.
    init(
        queries: QueryDefaults = QueryDefaults(retry: 0),
        mutations: MutationDefaults = MutationDefaults(),
        queryCacheConfig: QueryCacheConfig = QueryCacheConfig(),
        mutationCacheConfig: MutationCacheConfig = MutationCacheConfig(),
        errorHandler: (@MainActor (any Error) -> Void)? = nil
    ) {
        client = QueryClient(
            defaultOptions: DefaultOptions(queries: queries, mutations: mutations),
            clock: clock, focusManager: focus, onlineManager: online,
            queryCacheConfig: queryCacheConfig, mutationCacheConfig: mutationCacheConfig,
            errorHandler: errorHandler
        )
    }

    func advance(_ milliseconds: Int64) async {
        await clock.advance(by: milliseconds)
    }
}

/// Lets queued main-actor work run.
@MainActor
func settle() async {
    await ManualQueryClock.settle(200)
}

/// Yields until `condition` holds (query functions run off the main actor, so results arrive asynchronously).
@MainActor
func waitUntil(
    _ message: String = "condition",
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
) async {
    for _ in 0..<200_000 {
        if condition() { return }
        await Task.yield()
    }
    XCTFail("Timed out waiting for \(message)", file: file, line: line)
}

/// Options whose function returns `value()` and counts calls.
func countingOptions<T: Sendable>(
    _ key: QueryKey,
    counter: Counter,
    staleTime: StaleTime? = nil,
    _ value: @escaping @Sendable (Int) throws -> T
) -> QueryOptions<T> {
    QueryOptions(queryKey: key, queryFn: { _ in try value(counter.increment()) }, staleTime: staleTime.map { .value($0) })
}

/// Records an observer's current result, then every emitted result (what a TanStack listener array
/// holds: our observer starts with the optimistic first result instead of emitting it).
@MainActor
func recordResults<Raw, Data>(_ observer: QueryObserver<Raw, Data>) -> (Recorder<QueryResult<Data>>, QuerySubscription) {
    let recorder = Recorder<QueryResult<Data>>()
    recorder.append(observer.result)
    let subscription = observer.subscribe { recorder.append($0) }
    return (recorder, subscription)
}

/// Waits until `count` tasks sleep on the clock for work: query functions' own sleeps, retry delays and refetch
/// intervals (query functions run off the main actor). Gc, stale and throttled-save timers are not counted, so
/// a gc timer cannot satisfy the wait before the query function is really asleep.
@MainActor
func waitForSleepers(
    _ clock: ManualQueryClock, _ count: Int, file: StaticString = #filePath, line: UInt = #line
) async {
    await waitUntil("\(count) sleepers", file: file, line: line) { clock.workSleeperCount >= count }
}

/// Counts notifications of a query cache.
@MainActor
func countNotifications(_ cache: QueryCache) -> (Counter, QuerySubscription) {
    let counter = Counter()
    let subscription = cache.subscribe { counter.increment() }
    return (counter, subscription)
}

/// Records the kinds of a query cache's events.
@MainActor
func recordQueryEvents(_ cache: QueryCache) -> (Recorder<QueryCacheEvent>, QuerySubscription) {
    let recorder = Recorder<QueryCacheEvent>()
    let subscription = cache.subscribe { (event: QueryCacheEvent) in recorder.append(event) }
    return (recorder, subscription)
}

/// Records a mutation cache's events.
@MainActor
func recordMutationEvents(_ cache: MutationCache) -> (Recorder<MutationCacheEvent>, QuerySubscription) {
    let recorder = Recorder<MutationCacheEvent>()
    let subscription = cache.subscribe { (event: MutationCacheEvent) in recorder.append(event) }
    return (recorder, subscription)
}

/// Options for a query whose function sleeps `delay` ms on the clock, then returns `value`.
func sleepingOptions<T: Sendable>(
    _ key: QueryKey, _ clock: ManualQueryClock, delay: Int64 = 10, counter: Counter? = nil, _ value: T
) -> QueryOptions<T> {
    QueryOptions(queryKey: key, queryFn: { _ in
        counter?.increment()
        try await clock.sleep(milliseconds: delay)
        return value
    })
}
