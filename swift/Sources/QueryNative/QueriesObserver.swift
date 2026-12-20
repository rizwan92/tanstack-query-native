import Foundation
import Observation

// MARK: Entries

/// One entry of a `QueriesObserver` (W4-01): query options, plus an optional `select` (D16: `select` belongs to
/// the observer, not to `QueryOptions`). Every entry of one list has the same result data type `Data`; entries
/// may read different raw types through `select`.
///
/// ```swift
/// QueriesEntry(UserQueries.user(id))                              // Data == User
/// QueriesEntry(UserQueries.user(id), select: { $0.name })        // Data == String
/// ```
public struct QueriesEntry<Data: Sendable>: Sendable {
    let rawType: ObjectIdentifier
    let hash: @MainActor @Sendable (QueryClient) -> String
    let make: @MainActor @Sendable (QueryClient) -> QueriesChild<Data>
    /// Applies these options to a child made for the same raw type.
    let apply: @MainActor @Sendable (QueriesChild<Data>) -> Void
    /// The result these options would give on a child made for the same raw type, without subscribing.
    let optimistic: @MainActor @Sendable (QueriesChild<Data>) -> QueryResult<Data>

    /// An entry without `select`.
    public init(_ options: QueryOptions<Data>) {
        rawType = ObjectIdentifier(Data.self)
        hash = { client in client.resolve(options).queryHash }
        make = { client in QueriesChild(QueryObserver(client: client, options: options)) }
        apply = { child in (child.observer as? QueryObserver<Data, Data>)?.setOptions(options) }
        optimistic = { child in
            (child.observer as? QueryObserver<Data, Data>)?.getOptimisticResult(options) ?? child.currentResult()
        }
    }

    /// An entry whose result data is `select(data)` (W2-04 rules apply per entry).
    public init<Raw: Sendable>(_ options: QueryOptions<Raw>, select: @escaping @Sendable (Raw) throws -> Data) {
        rawType = ObjectIdentifier(Raw.self)
        hash = { client in client.resolve(options).queryHash }
        make = { client in QueriesChild(QueryObserver(client: client, options: options, select: select)) }
        apply = { child in (child.observer as? QueryObserver<Raw, Data>)?.setOptions(options, select: select) }
        optimistic = { child in
            (child.observer as? QueryObserver<Raw, Data>)?.getOptimisticResult(options) ?? child.currentResult()
        }
    }
}

/// A type-erased child `QueryObserver` of a `QueriesObserver`.
@MainActor
final class QueriesChild<Data: Sendable> {
    let observer: AnyObject
    let rawType: ObjectIdentifier
    let currentResult: @MainActor () -> QueryResult<Data>
    let currentQuery: @MainActor () -> any AnyQuery
    let queryHash: @MainActor () -> String
    let shouldThrowError: @MainActor () -> Bool
    private let subscribeFn: @MainActor (@escaping @MainActor (QueryResult<Data>) -> Void) -> QuerySubscription
    private var subscription: QuerySubscription?

    init<Raw: Sendable>(_ observer: QueryObserver<Raw, Data>) {
        self.observer = observer
        rawType = ObjectIdentifier(Raw.self)
        currentResult = { observer.result }
        currentQuery = { observer.query }
        queryHash = { observer.resolved.queryHash }
        shouldThrowError = { observer.shouldThrowError }
        subscribeFn = { listener in observer.subscribe(listener) }
    }

    var isSubscribed: Bool { subscription != nil }

    func subscribe(_ listener: @escaping @MainActor (QueryResult<Data>) -> Void) {
        guard subscription == nil else { return }
        subscription = subscribeFn(listener)
    }

    func unsubscribe() {
        let current = subscription
        subscription = nil
        current?.cancel()
    }
}

// MARK: Combine

/// A `combine` function with an identity (W4-02). TanStack compares combine functions by reference; Swift
/// closures cannot be compared, so the identity of this object stands for the function. Keep one instance
/// (for example a `static let`) to reuse the memoised value; a new instance counts as a new function.
public final class QueriesCombine<Data: Sendable, Combined: Sendable>: Sendable {
    let fn: @MainActor @Sendable ([QueryResult<Data>]) -> Combined

    /// Wraps `fn`.
    public init(_ fn: @escaping @MainActor @Sendable ([QueryResult<Data>]) -> Combined) {
        self.fn = fn
    }
}

/// What `QueriesObserver.getOptimisticResult` returns: the results a list would give now, and its combined value.
@MainActor
public struct QueriesOptimisticResult<Data: Sendable, Combined: Sendable> {
    /// The result of every entry, in order.
    public let results: [QueryResult<Data>]
    private let combineFn: @MainActor ([QueryResult<Data>]) -> Combined

    init(results: [QueryResult<Data>], combine: @escaping @MainActor ([QueryResult<Data>]) -> Combined) {
        self.results = results
        self.combineFn = combine
    }

    /// The combined value of `results` (default: these optimistic results), memoised like `combinedResult`.
    public func combined(_ results: [QueryResult<Data>]? = nil) -> Combined {
        combineFn(results ?? self.results)
    }
}

// MARK: Observer

/// Watches a list of queries (TanStack `QueriesObserver` / `useQueries`, W4-01…W4-04).
///
/// `result` is the list of `QueryResult`s in the given order; `combinedResult` is `combine(result)`, re-run only
/// when a result or the combine function changed (W4-02). Each entry is a normal `QueryObserver`, so every
/// single-query rule applies per entry (W4-04). Entries with an equal key share one query.
///
/// ```swift
/// let observer = QueriesObserver(client: client, queries: ids.map { UserQueries.user($0) }) { results in
///     results.compactMap(\.data)
/// }
/// let subscription = observer.subscribe { _ in print(observer.combinedResult) }
/// ```
@MainActor
@Observable
public final class QueriesObserver<Data: Sendable, Combined: Sendable> {
    /// The latest result of every entry, in order.
    public private(set) var result: [QueryResult<Data>]
    /// `combine(result)`; the same value until a result or the combine function changes.
    public private(set) var combinedResult: Combined

    /// The client this observer reads from.
    @ObservationIgnored public let client: QueryClient
    @ObservationIgnored private var entries: [QueriesEntry<Data>]
    @ObservationIgnored private var combine: QueriesCombine<Data, Combined>
    @ObservationIgnored private var children: [QueriesChild<Data>]
    @ObservationIgnored private let listeners = ListenerSet<[QueryResult<Data>]>()
    @ObservationIgnored private var memo: Memo
    @ObservationIgnored private var publishedGeneration: Int
    @ObservationIgnored private var nextGeneration = 1
    @ObservationIgnored private var isSettingQueries = false

    private struct Memo {
        let input: [QueryResult<Data>]
        let combine: ObjectIdentifier
        let value: Combined
        let generation: Int
    }

    /// Creates an observer over `entries` whose combined value is `combine(results)`.
    public init(client: QueryClient, queries entries: [QueriesEntry<Data>], combine: QueriesCombine<Data, Combined>) {
        self.client = client
        self.entries = entries
        self.combine = combine
        let children = entries.map { $0.make(client) }
        self.children = children
        let result = children.map { $0.currentResult() }
        self.result = result
        let value = combine.fn(result)
        self.combinedResult = value
        memo = Memo(input: result, combine: ObjectIdentifier(combine), value: value, generation: 0)
        publishedGeneration = 0
    }

    /// Creates an observer over `entries` whose combined value is `combine(results)`.
    public convenience init(
        client: QueryClient, queries entries: [QueriesEntry<Data>],
        combine: @escaping @MainActor @Sendable ([QueryResult<Data>]) -> Combined
    ) {
        self.init(client: client, queries: entries, combine: QueriesCombine(combine))
    }

    /// Creates an observer over `queries` whose combined value is `combine(results)`.
    public convenience init(
        client: QueryClient, queries: [QueryOptions<Data>],
        combine: @escaping @MainActor @Sendable ([QueryResult<Data>]) -> Combined
    ) {
        self.init(client: client, queries: queries.map(QueriesEntry.init), combine: QueriesCombine(combine))
    }

    /// Creates an observer over `queries` whose combined value is `combine(results)`.
    public convenience init(
        client: QueryClient, queries: [QueryOptions<Data>], combine: QueriesCombine<Data, Combined>
    ) {
        self.init(client: client, queries: queries.map(QueriesEntry.init), combine: combine)
    }

    /// True while the observer has at least one subscription.
    public var isSubscribed: Bool { !listeners.isEmpty }

    /// The query each entry watches, in order.
    public var queries: [any AnyQuery] { children.map { $0.currentQuery() } }

    /// The child `QueryObserver` of each entry, in order (each is a `QueryObserver<Raw, Data>`).
    public var observers: [AnyObject] { children.map(\.observer) }

    // MARK: Subscribing

    /// Starts watching: the first subscription subscribes every entry (each applies its mount rule).
    /// `listener` gets the results whenever the combined value changes, or when an entry fails with an error its
    /// `throwOnError` says to throw. The subscription keeps this observer alive until it is cancelled.
    @discardableResult
    public func subscribe(_ listener: @escaping @MainActor ([QueryResult<Data>]) -> Void = { _ in }) -> QuerySubscription {
        let id = listeners.add(listener)
        if listeners.count == 1 {
            for child in children { subscribe(child) }
        }
        return QuerySubscription { self.removeListener(id) }
    }

    private func removeListener(_ id: Int) {
        guard listeners.remove(id), listeners.isEmpty else { return }
        for child in children { child.unsubscribe() }
    }

    private func subscribe(_ child: QueriesChild<Data>) {
        child.subscribe { [weak self, weak child] result in
            guard let self, let child else { return }
            self.childDidUpdate(child, result)
        }
    }

    private func childDidUpdate(_ child: QueriesChild<Data>, _ childResult: QueryResult<Data>) {
        guard let index = children.firstIndex(where: { $0 === child }) else { return }
        result[index] = childResult
        if isSettingQueries { return }
        publish(force: { child.shouldThrowError() })
    }

    // MARK: Changing the list

    /// Replaces the list: entries are matched to the current observers by query hash (in order, so duplicate
    /// keys get one observer each); matched observers get the new options, new entries get new observers and
    /// observers of removed entries unsubscribe. `combine` replaces the combine function (nil keeps it).
    public func setQueries(_ entries: [QueriesEntry<Data>], combine: QueriesCombine<Data, Combined>? = nil) {
        isSettingQueries = true
        let previous = children
        let previousResult = result
        let matches = match(entries)
        for match in matches where !match.isNew { match.entry.apply(match.child) }
        let next = matches.map(\.child)
        let nextResult = next.map { $0.currentResult() }
        let combineChanged = combine.map { $0 !== self.combine } ?? false
        if let combine { self.combine = combine }
        self.entries = entries
        let structural = previous.count != next.count || zip(previous, next).contains { $0 !== $1 }
        let resultChanged = structural
            || zip(nextResult, previousResult).contains { !$0.hasSameContent(as: $1) }
        guard structural || resultChanged || combineChanged else {
            isSettingQueries = false
            return
        }
        if structural { children = next }
        if resultChanged { result = nextResult }
        if structural && isSubscribed {
            for old in previous where !next.contains(where: { $0 === old }) { old.unsubscribe() }
            for new in next where !new.isSubscribed { subscribe(new) }
        }
        isSettingQueries = false
        publish(force: { false })
    }

    /// Replaces the list with plain options (see `setQueries(_:combine:)`).
    public func setQueries(_ queries: [QueryOptions<Data>], combine: QueriesCombine<Data, Combined>? = nil) {
        setQueries(queries.map(QueriesEntry.init), combine: combine)
    }

    /// Replaces the list and the combine function (a closure always counts as a new function).
    public func setQueries(
        _ entries: [QueriesEntry<Data>], combine: @escaping @MainActor @Sendable ([QueryResult<Data>]) -> Combined
    ) {
        setQueries(entries, combine: QueriesCombine(combine))
    }

    private struct Match {
        let entry: QueriesEntry<Data>
        let child: QueriesChild<Data>
        let isNew: Bool
    }

    private func match(_ entries: [QueriesEntry<Data>]) -> [Match] {
        var pool: [String: [QueriesChild<Data>]] = [:]
        for child in children { pool[child.queryHash(), default: []].append(child) }
        return entries.map { entry in
            let hash = entry.hash(client)
            if var candidates = pool[hash], let index = candidates.firstIndex(where: { $0.rawType == entry.rawType }) {
                let child = candidates.remove(at: index)
                pool[hash] = candidates
                return Match(entry: entry, child: child, isNew: false)
            }
            return Match(entry: entry, child: entry.make(client), isNew: true)
        }
    }

    // MARK: Results

    /// The results `entries` would give now, without subscribing or changing `result` (the first frame of a
    /// screen, W3-13). `combine` (default: the current one) gives the combined value, memoised (W4-02).
    public func getOptimisticResult(
        _ entries: [QueriesEntry<Data>], combine: QueriesCombine<Data, Combined>? = nil
    ) -> QueriesOptimisticResult<Data, Combined> {
        let results = match(entries).map { match in
            match.isNew ? match.child.currentResult() : match.entry.optimistic(match.child)
        }
        let combine = combine ?? self.combine
        return QueriesOptimisticResult(results: results) { [self] input in
            combined(input, using: combine).value
        }
    }

    /// The results `queries` would give now (see `getOptimisticResult(_:combine:)`).
    public func getOptimisticResult(
        _ queries: [QueryOptions<Data>], combine: QueriesCombine<Data, Combined>? = nil
    ) -> QueriesOptimisticResult<Data, Combined> {
        getOptimisticResult(queries.map(QueriesEntry.init), combine: combine)
    }

    /// W4-02: `combine(input)`, re-run only when the input results (same comparison as emission, B04) or the
    /// combine function changed. A new value equal to the old one (`==` on `Equatable` values) keeps the old one.
    private func combined(
        _ input: [QueryResult<Data>], using combine: QueriesCombine<Data, Combined>
    ) -> (value: Combined, generation: Int) {
        let id = ObjectIdentifier(combine)
        if memo.combine == id, memo.input.count == input.count,
           !zip(memo.input, input).contains(where: { !$0.hasSameContent(as: $1) }) {
            return (memo.value, memo.generation)
        }
        let value = combine.fn(input)
        if dynamicEquals(value, memo.value) {
            memo = Memo(input: input, combine: id, value: memo.value, generation: memo.generation)
        } else {
            memo = Memo(input: input, combine: id, value: value, generation: nextGeneration)
            nextGeneration += 1
        }
        return (memo.value, memo.generation)
    }

    /// Updates `combinedResult` and tells listeners when it changed (or when `force` says so).
    private func publish(force: () -> Bool) {
        let (value, generation) = combined(result, using: combine)
        let changed = generation != publishedGeneration
        if changed {
            publishedGeneration = generation
            combinedResult = value
        }
        guard !listeners.isEmpty, changed || force() else { return }
        let snapshot = result
        let notifyManager = client.notifyManager
        notifyManager.batch {
            for listener in listeners.functions {
                notifyManager.schedule { listener(snapshot) }
            }
        }
    }
}

extension QueriesObserver where Combined == [QueryResult<Data>] {
    /// Creates an observer over `entries`; `combinedResult` is the list of results.
    public convenience init(client: QueryClient, queries entries: [QueriesEntry<Data>]) {
        self.init(client: client, queries: entries, combine: QueriesCombine { $0 })
    }

    /// Creates an observer over `queries`; `combinedResult` is the list of results.
    public convenience init(client: QueryClient, queries: [QueryOptions<Data>]) {
        self.init(client: client, queries: queries.map(QueriesEntry.init))
    }
}

// MARK: Streams (W4-03)

extension QueryClient {
    /// A stream of the results of `queries` (TanStack `useQueries`): the current value first, then every change.
    public func watchQueries<T: Sendable>(_ queries: [QueryOptions<T>]) -> QueryStream<[QueryResult<T>]> {
        watchQueries(queries.map(QueriesEntry.init), combine: QueriesCombine { $0 })
    }

    /// A stream of the results of `entries`.
    public func watchQueries<T: Sendable>(_ entries: [QueriesEntry<T>]) -> QueryStream<[QueryResult<T>]> {
        watchQueries(entries, combine: QueriesCombine { $0 })
    }

    /// A stream of `combine(results)` for `queries`; a new value only when the combined value changed (W4-02).
    public func watchQueries<T: Sendable, R: Sendable>(
        _ queries: [QueryOptions<T>], combine: @escaping @MainActor @Sendable ([QueryResult<T>]) -> R
    ) -> QueryStream<R> {
        watchQueries(queries.map(QueriesEntry.init), combine: QueriesCombine(combine))
    }

    /// A stream of `combine(results)` for `entries`.
    public func watchQueries<T: Sendable, R: Sendable>(
        _ entries: [QueriesEntry<T>], combine: @escaping @MainActor @Sendable ([QueryResult<T>]) -> R
    ) -> QueryStream<R> {
        watchQueries(entries, combine: QueriesCombine(combine))
    }

    /// A stream of `combine(results)` for `entries`.
    public func watchQueries<T: Sendable, R: Sendable>(
        _ entries: [QueriesEntry<T>], combine: QueriesCombine<T, R>
    ) -> QueryStream<R> {
        QueryStream { [self] emit in
            let observer = QueriesObserver(client: self, queries: entries, combine: combine)
            emit(observer.combinedResult)
            let subscription = observer.subscribe { [weak observer] _ in
                guard let observer else { return }
                emit(observer.combinedResult)
            }
            return subscription
        }
    }
}
