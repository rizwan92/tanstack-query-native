import Observation
import QueryNative
import SwiftUI

/// Holds the observer of a `@Queries` view and memoises its combined value for one render.
@MainActor
final class QueriesBox<Data: Sendable, Combined> {
    var observer: QueriesObserver<Data, [QueryResult<Data>]>?
    var subscription: QuerySubscription?
    /// Bumped by every `update()` (each render may bring a new combine closure).
    var render = 0
    var memo: (render: Int, value: Combined)?

    nonisolated init() {}

    deinit {
        if let subscription {
            Task { @MainActor in subscription.cancel() }
        }
    }
}

/// Reads many queries in a SwiftUI view (TanStack `useQueries`, W4-03):
///
/// ```swift
/// @Queries(ids.map { UserQueries.user($0) }) var users          // [QueryResult<User>]
/// @Queries(ids.map { UserQueries.user($0) }, combine: { $0.compactMap(\.data) }) var loaded   // [User]
/// ```
///
/// Uses the client from `.queryClient(_:)`, subscribes while the view exists and updates the list on every
/// render (`setQueries`). `combine` runs at most once per render; the view redraws only for the results it reads.
@MainActor
@propertyWrapper
public struct Queries<Data: Sendable, Combined>: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    @State private var box = QueriesBox<Data, Combined>()
    private let entries: [QueriesEntry<Data>]
    private let combine: @MainActor ([QueryResult<Data>]) -> Combined

    /// Watches `queries`; the value is their results.
    public init(_ queries: [QueryOptions<Data>]) where Combined == [QueryResult<Data>] {
        self.init(queries.map(QueriesEntry.init), combine: { $0 })
    }

    /// Watches `entries` (options with an optional `select`); the value is their results.
    public init(_ entries: [QueriesEntry<Data>]) where Combined == [QueryResult<Data>] {
        self.init(entries, combine: { $0 })
    }

    /// Watches `queries`; the value is `combine(results)`.
    public init(_ queries: [QueryOptions<Data>], combine: @escaping @MainActor ([QueryResult<Data>]) -> Combined) {
        self.init(queries.map(QueriesEntry.init), combine: combine)
    }

    /// Watches `entries`; the value is `combine(results)`.
    public init(_ entries: [QueriesEntry<Data>], combine: @escaping @MainActor ([QueryResult<Data>]) -> Combined) {
        self.entries = entries
        self.combine = combine
    }

    /// The combined value (before the first update: the combine of empty results).
    public var wrappedValue: Combined {
        guard let observer = box.observer else {
            return combine(Array(repeating: .empty, count: entries.count))
        }
        let results = observer.result
        if let memo = box.memo, memo.render == box.render { return memo.value }
        let value = combine(results)
        box.memo = (box.render, value)
        return value
    }

    /// The observer (`result`, `queries`, `observers`); nil before the first update.
    public var projectedValue: QueriesObserver<Data, [QueryResult<Data>]>? {
        box.observer
    }

    /// Called by SwiftUI before `body`: creates the observer or gives it the current list.
    public mutating func update() {
        box.render += 1
        if let observer = box.observer {
            observer.setQueries(entries)
        } else {
            let observer = QueriesObserver(client: requireClient(client), queries: entries)
            box.observer = observer
            box.subscription = observer.subscribe()
        }
    }
}
