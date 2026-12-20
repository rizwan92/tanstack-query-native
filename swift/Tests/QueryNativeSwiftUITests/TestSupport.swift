import Foundation
import Observation
import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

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
}

/// Counts calls from any thread.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    @discardableResult func increment() -> Int { lock.withLock { count += 1; return count } }
}

/// A gate that query/mutation functions await until the test opens it.
final class Latch: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumeNow: Bool = lock.withLock {
                if isOpen { return true }
                waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }

    func open() {
        let all: [CheckedContinuation<Void, Never>] = lock.withLock {
            isOpen = true
            defer { waiters.removeAll() }
            return waiters
        }
        all.forEach { $0.resume() }
    }
}

/// Values recorded from view bodies (what a React test pushes into `states` on every render).
@MainActor
final class RenderLog<Value> {
    private(set) var values: [Value] = []
    var last: Value? { values.last }
    var count: Int { values.count }
    func append(_ value: Value) { values.append(value) }

    /// The values with consecutive duplicates removed (SwiftUI may evaluate a body twice for one state).
    func distinct(by key: (Value) -> some Equatable) -> [Value] {
        var result: [Value] = []
        for value in values where result.last.map({ key($0) != key(value) }) ?? true {
            result.append(value)
        }
        return result
    }
}

/// A value a test changes to re-render a view with new props (React `rerender`).
@MainActor
@Observable
final class Props<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }
}

/// Renders `content(props.value)`; re-renders when the test sets `props.value`.
struct Driven<Value, Content: View>: View {
    let props: Props<Value>
    @ViewBuilder let content: (Value) -> Content
    var body: some View { content(props.value) }
}

/// One query client per test with a manual clock and its own managers. Tests default to `retry: 0`.
@MainActor
final class SUIEnv {
    let clock = ManualQueryClock()
    let focus = FocusManager()
    let online = OnlineManager()
    let client: QueryClient

    init(
        queries: QueryDefaults = QueryDefaults(retry: 0),
        mutations: MutationDefaults = MutationDefaults(),
        queryCacheConfig: QueryCacheConfig = QueryCacheConfig(),
        mutationCacheConfig: MutationCacheConfig = MutationCacheConfig()
    ) {
        client = QueryClient(
            defaultOptions: DefaultOptions(queries: queries, mutations: mutations),
            clock: clock, focusManager: focus, onlineManager: online,
            queryCacheConfig: queryCacheConfig, mutationCacheConfig: mutationCacheConfig
        )
    }

    /// Hosts `content` below `.queryClient(client, wirePlatform: false)` and renders it once.
    func mount<V: View>(@ViewBuilder _ content: () -> V) async -> ViewHost {
        let host = ViewHost(content().queryClient(client, wirePlatform: false))
        await host.render()
        return host
    }

    /// Advances the manual clock, then lets the views render.
    func advance(_ milliseconds: Int64, host: ViewHost? = nil) async {
        await clock.advance(by: milliseconds)
        if let host { await host.render() } else { await ManualQueryClock.settle(200) }
    }

    /// Number of observers on the query with `key` (0 when it is not cached).
    func observerCount(_ key: QueryKey) -> Int {
        client.queryCache.find(QueryFilters(queryKey: key, exact: true))?.observerCount ?? 0
    }
}

/// Yields until `condition` holds.
@MainActor
func waitUntil(
    _ message: String = "condition", host: ViewHost? = nil,
    file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool
) async {
    for _ in 0..<2_000 {
        if condition() { return }
        if let host { await host.render(1) } else { await Task.yield() }
    }
    XCTFail("Timed out waiting for \(message)", file: file, line: line)
}

/// Options whose function sleeps `delay` ms on the env clock, then returns `value(call number)`.
func sleepingOptions<T: Sendable>(
    _ key: QueryKey, _ clock: ManualQueryClock, delay: Int64 = 10, counter: Counter? = nil,
    _ value: @escaping @Sendable (Int) throws -> T
) -> QueryOptions<T> {
    QueryOptions(queryKey: key, queryFn: { _ in
        let call = counter?.increment() ?? 0
        try await clock.sleep(milliseconds: delay)
        return try value(call)
    })
}

// MARK: Probe views

/// A view with one `@Query`; `onRender` gets the result and the observer on every body evaluation.
struct QueryProbe<Raw: Sendable, Data: Sendable>: View {
    @Query<Raw, Data> var result: QueryResult<Data>
    let onRender: @MainActor (QueryResult<Data>, QueryObserver<Raw, Data>?) -> Void

    init(_ options: QueryOptions<Raw>, onRender: @escaping @MainActor (QueryResult<Data>, QueryObserver<Raw, Data>?) -> Void)
    where Data == Raw {
        _result = Query(options)
        self.onRender = onRender
    }

    init(
        _ options: QueryOptions<Raw>, select: @escaping @Sendable (Raw) -> Data,
        onRender: @escaping @MainActor (QueryResult<Data>, QueryObserver<Raw, Data>?) -> Void
    ) {
        _result = Query(options, select: select)
        self.onRender = onRender
    }

    var body: some View {
        onRender(result, $result)
        return Text(verbatim: "\(result.status) \(result.fetchStatus)")
    }
}

/// A view with one `@InfiniteQuery`.
struct InfiniteProbe<Page: Sendable, Param: Sendable>: View {
    @InfiniteQuery<Page, Param> var result: InfiniteQueryResult<Page, Param>
    let onRender: @MainActor (InfiniteQueryResult<Page, Param>, InfiniteQueryObserver<Page, Param>?) -> Void

    init(
        _ options: InfiniteQueryOptions<Page, Param>,
        onRender: @escaping @MainActor (InfiniteQueryResult<Page, Param>, InfiniteQueryObserver<Page, Param>?) -> Void
    ) {
        _result = InfiniteQuery(options)
        self.onRender = onRender
    }

    var body: some View {
        onRender(result, $result)
        return Text(verbatim: "\(result.status)")
    }
}

/// A view with one `@Mutation`; `onRender` gets the observer (read its `state`, call `mutate`).
struct MutationProbe<Data: Sendable, Variables: Sendable, Context: Sendable>: View {
    @Mutation<Data, Variables, Context> var mutation: MutationObserver<Data, Variables, Context>
    let onRender: @MainActor (MutationObserver<Data, Variables, Context>) -> Void

    init(
        _ options: MutationOptions<Data, Variables, Context>,
        onRender: @escaping @MainActor (MutationObserver<Data, Variables, Context>) -> Void
    ) {
        _mutation = Mutation(options)
        self.onRender = onRender
    }

    var body: some View {
        onRender(mutation)
        return Text(verbatim: "\(mutation.status)")
    }
}

/// A view with one `@Queries`.
struct QueriesProbe<Data: Sendable, Combined>: View {
    @Queries<Data, Combined> var value: Combined
    let onRender: @MainActor (Combined, QueriesObserver<Data, [QueryResult<Data>]>?) -> Void

    init(
        _ queries: Queries<Data, Combined>,
        onRender: @escaping @MainActor (Combined, QueriesObserver<Data, [QueryResult<Data>]>?) -> Void
    ) {
        _value = queries
        self.onRender = onRender
    }

    var body: some View {
        onRender(value, $value)
        return Text(verbatim: "queries")
    }
}

/// Records `@IsFetching` on every render.
struct IsFetchingProbe: View {
    @IsFetching var count: Int
    let onRender: @MainActor (Int) -> Void

    init(_ filters: QueryFilters = QueryFilters(), onRender: @escaping @MainActor (Int) -> Void) {
        _count = IsFetching(filters)
        self.onRender = onRender
    }

    var body: some View {
        onRender(count)
        return Text(verbatim: "\(count)")
    }
}

/// Records `@IsMutating` on every render.
struct IsMutatingProbe: View {
    @IsMutating var count: Int
    let onRender: @MainActor (Int) -> Void

    init(_ filters: MutationFilters = MutationFilters(), onRender: @escaping @MainActor (Int) -> Void) {
        _count = IsMutating(filters)
        self.onRender = onRender
    }

    var body: some View {
        onRender(count)
        return Text(verbatim: "\(count)")
    }
}

/// Records `@MutationStates` on every render.
struct MutationStatesProbe<Result>: View {
    /// Stored without the attribute (the attribute would pick the `AnyMutationState` default init); SwiftUI still
    /// updates it because it is a `DynamicProperty` stored property.
    var states: MutationStates<Result>
    let onRender: @MainActor ([Result]) -> Void

    init(_ wrapper: MutationStates<Result>, onRender: @escaping @MainActor ([Result]) -> Void) {
        states = wrapper
        self.onRender = onRender
    }

    var body: some View {
        onRender(states.wrappedValue)
        return Text(verbatim: "\(states.wrappedValue.count)")
    }
}
