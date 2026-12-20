import Observation
import QueryNative
import SwiftUI

/// Owns an observer for the lifetime of a view's identity; unsubscribes when the view goes away.
@MainActor
final class ObserverBox<Observer: AnyObject> {
    var observer: Observer?
    var subscription: QuerySubscription?
    /// The `WrapperToken` of the wrapper whose options the observer has.
    var appliedToken = 0

    nonisolated init() {}

    deinit {
        if let subscription {
            Task { @MainActor in subscription.cancel() }
        }
    }
}

/// Identifies one wrapper value. SwiftUI calls `update()` on every body evaluation, also when only the view's own
/// observed state changed and its parent did not build a new wrapper. Options are passed to the observer only for a
/// new wrapper: re-applying them would re-run `select`, and writing observed options from `update()` can loop renders.
@MainActor
enum WrapperToken {
    private static var last = 0
    static func next() -> Int {
        last += 1
        return last
    }
}

/// Reads one query in a SwiftUI view: `@Query(TodoQueries.list) var todos`.
/// Uses the client from `.queryClient(_:)`, subscribes while the view exists, re-keys when the
/// options change, and redraws on every new `QueryResult`.
@MainActor
@propertyWrapper
public struct Query<Raw: Sendable, Data: Sendable>: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    @State private var box = ObserverBox<QueryObserver<Raw, Data>>()
    private let token = WrapperToken.next()
    private let options: QueryOptions<Raw>
    private let select: @Sendable (Raw) -> Data

    /// Watches `options`.
    public init(_ options: QueryOptions<Raw>) where Data == Raw {
        self.options = options
        self.select = { $0 }
    }

    /// Watches `options` and transforms the data with `select`.
    public init(_ options: QueryOptions<Raw>, select: @escaping @Sendable (Raw) -> Data) {
        self.options = options
        self.select = select
    }

    /// The current result.
    public var wrappedValue: QueryResult<Data> {
        box.observer?.result ?? .empty
    }

    /// The observer (for `refetch()` and similar); nil before the first update.
    public var projectedValue: QueryObserver<Raw, Data>? {
        box.observer
    }

    /// Called by SwiftUI before `body`: creates or updates the observer.
    public mutating func update() {
        if let observer = box.observer {
            guard box.appliedToken != token else { return }
            box.appliedToken = token
            observer.setOptions(options, select: select)
        } else {
            box.appliedToken = token
            let observer = QueryObserver(client: requireClient(client), options: options, select: select)
            box.observer = observer
            box.subscription = observer.subscribe()
        }
    }
}

/// Reads one infinite query in a SwiftUI view: `@InfiniteQuery(FeedQueries.feed) var feed`.
@MainActor
@propertyWrapper
public struct InfiniteQuery<Page: Sendable, Param: Sendable>: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    @State private var box = ObserverBox<InfiniteQueryObserver<Page, Param>>()
    private let token = WrapperToken.next()
    private let options: InfiniteQueryOptions<Page, Param>

    /// Watches `options`.
    public init(_ options: InfiniteQueryOptions<Page, Param>) {
        self.options = options
    }

    /// The current result, with `fetchNextPage()` / `fetchPreviousPage()`.
    public var wrappedValue: InfiniteQueryResult<Page, Param> {
        box.observer?.result ?? .empty
    }

    /// The observer; nil before the first update.
    public var projectedValue: InfiniteQueryObserver<Page, Param>? {
        box.observer
    }

    /// Called by SwiftUI before `body`: creates or updates the observer.
    public mutating func update() {
        if let observer = box.observer {
            guard box.appliedToken != token else { return }
            box.appliedToken = token
            observer.setOptions(options)
        } else {
            box.appliedToken = token
            let observer = InfiniteQueryObserver(client: requireClient(client), options: options)
            box.observer = observer
            box.subscription = observer.subscribe()
        }
    }
}

/// A mutation in a SwiftUI view: `@Mutation(TodoMutations.add) var addTodo`, then
/// `addTodo.mutate(title)` and `addTodo.isPending`.
@MainActor
@propertyWrapper
public struct Mutation<Data: Sendable, Variables: Sendable, Context: Sendable>: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    @State private var box = ObserverBox<MutationObserver<Data, Variables, Context>>()
    private let token = WrapperToken.next()
    private let options: MutationOptions<Data, Variables, Context>

    /// Uses `options` for every `mutate`.
    public init(_ options: MutationOptions<Data, Variables, Context>) {
        self.options = options
    }

    /// The mutation observer (`mutate`, `mutateAsync`, `reset`, `state`).
    public var wrappedValue: MutationObserver<Data, Variables, Context> {
        guard let observer = box.observer else {
            preconditionFailure("@Mutation read before SwiftUI installed it (read it from body).")
        }
        return observer
    }

    /// Called by SwiftUI before `body`: creates or updates the observer.
    public mutating func update() {
        if let observer = box.observer {
            guard box.appliedToken != token else { return }
            box.appliedToken = token
            observer.setOptions(options)
        } else {
            box.appliedToken = token
            let observer = MutationObserver(client: requireClient(client), options: options)
            box.observer = observer
            // W3-06: the view's subscription keeps its mutation in the cache; it ends with the view.
            let subscription = observer.subscribe { _ in }
            box.subscription = QuerySubscription {
                subscription.cancel()
                // The view is gone: like react-query (no listeners), per-call `mutate` callbacks no longer run.
                observer.reset()
            }
        }
    }
}
