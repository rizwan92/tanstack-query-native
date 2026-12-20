import Observation
import QueryNative
import SwiftUI

/// Holds a value computed from a cache and redraws the view only when the value changes.
/// The first value is computed during `update()` without notifying (the view is already rendering). A burst of
/// cache events (47 `setQueryData` calls in a row) is read once, on the next main-actor turn.
@MainActor
final class CacheValueBox<Value>: Observable {
    private let registrar = ObservationRegistrar()
    private var stored: Value?
    private var compute: (@MainActor () -> Value)?
    private var equals: (Value, Value) -> Bool = { _, _ in false }
    private var subscription: QuerySubscription?
    private weak var client: QueryClient?
    private var refreshScheduled = false

    nonisolated init() {}

    deinit {
        if let subscription {
            Task { @MainActor in subscription.cancel() }
        }
    }

    var value: Value? {
        registrar.access(self, keyPath: \.value)
        return stored
    }

    /// Called from `update()`: stores the newest `compute` (filters may change between renders) and subscribes once
    /// per client. Only the first call computes at once (the first frame shows the real value). Later calls
    /// recompute on the next main-actor turn: a read inside `update()` would make SwiftUI track the cache and redraw
    /// the view on every cache change, not only when the value changes.
    func update(
        client: QueryClient,
        equals: @escaping (Value, Value) -> Bool,
        compute: @escaping @MainActor () -> Value,
        subscribe: (QueryClient, @escaping @MainActor () -> Void) -> QuerySubscription
    ) {
        self.compute = compute
        self.equals = equals
        if self.client !== client || subscription == nil {
            subscription?.cancel()
            self.client = client
            subscription = subscribe(client) { [weak self] in self?.scheduleRefresh() }
        }
        if stored == nil {
            refresh(notify: false)
        } else {
            scheduleRefresh()
        }
    }

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            self.refresh(notify: true)
        }
    }

    private func refresh(notify: Bool) {
        guard let compute else { return }
        let next = compute()
        if let stored, equals(stored, next) { return }
        if notify {
            registrar.withMutation(of: self, keyPath: \.value) { stored = next }
        } else {
            stored = next
        }
    }
}

/// The number of matching queries that are fetching (TanStack `useIsFetching`):
/// `@IsFetching var fetching` or `@IsFetching(QueryFilters(queryKey: ["todos"])) var fetchingTodos`.
/// The view redraws only when the count changes.
@MainActor
@propertyWrapper
public struct IsFetching: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    @State private var box = CacheValueBox<Int>()
    private let filters: QueryFilters

    /// Counts fetching queries that match `filters` (default: every query).
    public init(_ filters: QueryFilters = QueryFilters()) {
        self.filters = filters
    }

    /// The current count.
    public var wrappedValue: Int { box.value ?? 0 }

    /// Called by SwiftUI before `body`.
    public mutating func update() {
        let client = requireClient(client)
        let filters = self.filters
        box.update(
            client: client, equals: { $0 == $1 },
            compute: { client.isFetching(filters) },
            subscribe: { client, onChange in client.queryCache.subscribe(onChange) }
        )
    }
}

/// The number of matching mutations that are pending (TanStack `useIsMutating`):
/// `@IsMutating(MutationFilters(mutationKey: ["addTodo"])) var adding`.
/// The view redraws only when the count changes.
@MainActor
@propertyWrapper
public struct IsMutating: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    @State private var box = CacheValueBox<Int>()
    private let filters: MutationFilters

    /// Counts pending mutations that match `filters` (default: every mutation).
    public init(_ filters: MutationFilters = MutationFilters()) {
        self.filters = filters
    }

    /// The current count.
    public var wrappedValue: Int { box.value ?? 0 }

    /// Called by SwiftUI before `body`.
    public mutating func update() {
        let client = requireClient(client)
        let filters = self.filters
        box.update(
            client: client, equals: { $0 == $1 },
            compute: { client.isMutating(filters) },
            subscribe: { client, onChange in client.mutationCache.subscribe(onChange) }
        )
    }
}

/// `select` of every matching mutation in the cache, oldest first (TanStack `useMutationState`):
///
/// ```swift
/// @MutationStates(MutationFilters(mutationKey: ["addTodo"], status: .pending), select: { $0.anyState.variables as? String })
/// var pendingTitles: [String?]
/// @MutationStates var all: [AnyMutationState]
/// ```
///
/// With `Equatable` results the view redraws only when the array changes; otherwise on every mutation cache event.
/// (Named `MutationStates` because `QueryNative.MutationState` is the state of one mutation.)
@MainActor
@propertyWrapper
public struct MutationStates<Result>: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    @State private var box = CacheValueBox<[Result]>()
    private let filters: MutationFilters
    private let select: @MainActor (any AnyMutation) -> Result
    private let equals: ([Result], [Result]) -> Bool

    /// The `select` of each matching mutation.
    public init(_ filters: MutationFilters = MutationFilters(), select: @escaping @MainActor (any AnyMutation) -> Result) {
        self.filters = filters
        self.select = select
        self.equals = { _, _ in false }
    }

    /// The `select` of each matching mutation; an equal array does not redraw.
    public init(
        _ filters: MutationFilters = MutationFilters(), select: @escaping @MainActor (any AnyMutation) -> Result
    ) where Result: Equatable {
        self.filters = filters
        self.select = select
        self.equals = { $0 == $1 }
    }

    /// The type-erased state of each matching mutation.
    public init(_ filters: MutationFilters = MutationFilters()) where Result == AnyMutationState {
        self.filters = filters
        self.select = { $0.anyState }
        self.equals = { _, _ in false }
    }

    /// The current values.
    public var wrappedValue: [Result] { box.value ?? [] }

    /// Called by SwiftUI before `body`.
    public mutating func update() {
        let client = requireClient(client)
        let filters = self.filters
        let select = self.select
        box.update(
            client: client, equals: equals,
            compute: { client.mutationState(filters, select: select) },
            subscribe: { client, onChange in client.mutationCache.subscribe(onChange) }
        )
    }
}
