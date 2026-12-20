import Foundation

/// What changed a query's state (W3-02), carried by `QueryCacheEvent.Kind.updated`.
public enum QueryAction: Sendable, Hashable {
    /// A fetch started.
    case fetch
    /// A fetch succeeded, or data was written (`setQueryData`).
    case success
    /// A fetch failed.
    case error
    /// One attempt failed (a retry may follow).
    case failed
    /// The fetch paused (offline or unfocused retry).
    case pause
    /// A paused fetch continued.
    case `continue`
    /// `invalidateQueries` marked the query invalidated.
    case invalidate
    /// The state was replaced: reset, cancel, or `initialData` filled in.
    case setState
}

/// An event of the query cache (W3-02). Every event carries the query.
@MainActor
public struct QueryCacheEvent {
    /// The kind of event.
    public enum Kind: Sendable, Hashable {
        /// A query was added to the cache.
        case added
        /// A query was removed from the cache.
        case removed
        /// A query's state changed.
        case updated(QueryAction)
        /// An observer started watching the query.
        case observerAdded
        /// An observer stopped watching the query.
        case observerRemoved
        /// An observer's result changed.
        case observerResultsUpdated
        /// An observer got new options.
        case observerOptionsUpdated
    }

    /// The kind of event.
    public let kind: Kind
    /// The query.
    public let query: any AnyQuery
    /// The observer, for `observer…` events.
    public let observer: AnyObject?

    /// Creates an event.
    public init(kind: Kind, query: any AnyQuery, observer: AnyObject? = nil) {
        self.kind = kind
        self.query = query
        self.observer = observer
    }

    /// The action of an `updated` event, else nil.
    public var action: QueryAction? {
        if case .updated(let action) = kind { return action }
        return nil
    }
}

/// Callbacks for every query of a client (W3-03), given at client creation. They run once per fetch
/// outcome (not for cancellation), before observers are notified.
public struct QueryCacheConfig: Sendable {
    /// After a successful fetch: the data and the query.
    public var onSuccess: (@MainActor @Sendable (_ data: any Sendable, _ query: any AnyQuery) -> Void)?
    /// After a failed fetch: the error and the query.
    public var onError: (@MainActor @Sendable (_ error: any Error, _ query: any AnyQuery) -> Void)?
    /// After either: the data (success) or the error (failure), and the query.
    public var onSettled: (@MainActor @Sendable (
        _ data: (any Sendable)?, _ error: (any Error)?, _ query: any AnyQuery
    ) -> Void)?

    /// Creates the callbacks; every one is optional.
    public init(
        onSuccess: (@MainActor @Sendable (_ data: any Sendable, _ query: any AnyQuery) -> Void)? = nil,
        onError: (@MainActor @Sendable (_ error: any Error, _ query: any AnyQuery) -> Void)? = nil,
        onSettled: (@MainActor @Sendable (
            _ data: (any Sendable)?, _ error: (any Error)?, _ query: any AnyQuery
        ) -> Void)? = nil
    ) {
        self.onSuccess = onSuccess
        self.onError = onError
        self.onSettled = onSettled
    }
}

/// What changed a mutation's state (W3-04), carried by `MutationCacheEvent.Kind.updated`.
public enum MutationAction: Sendable, Hashable {
    /// The mutation started (`pending`).
    case pending
    /// It succeeded.
    case success
    /// It failed.
    case error
    /// One attempt failed (a retry may follow).
    case failed
    /// It paused (offline, unfocused retry, or waiting for its scope).
    case pause
    /// It continued after a pause.
    case `continue`
    /// Its state changed otherwise (the `onMutate` result was stored).
    case setState
}

/// An event of the mutation cache (W3-04).
@MainActor
public struct MutationCacheEvent {
    /// The kind of event.
    public enum Kind: Sendable, Hashable {
        /// A mutation was added.
        case added
        /// A mutation was removed (also sent for one that was already gone).
        case removed
        /// A mutation's state changed.
        case updated(MutationAction)
        /// An observer started watching the mutation.
        case observerAdded
        /// An observer stopped watching the mutation.
        case observerRemoved
        /// A mutation observer got changed options (`mutation` is its current mutation, or nil).
        case observerOptionsUpdated
    }

    /// The kind of event.
    public let kind: Kind
    /// The mutation; nil only for `observerOptionsUpdated` from an observer that has not mutated yet.
    public let mutation: (any AnyMutation)?
    /// The observer, for `observer…` events.
    public let observer: AnyObject?

    /// Creates an event.
    public init(kind: Kind, mutation: (any AnyMutation)?, observer: AnyObject? = nil) {
        self.kind = kind
        self.mutation = mutation
        self.observer = observer
    }

    /// The action of an `updated` event, else nil.
    public var action: MutationAction? {
        if case .updated(let action) = kind { return action }
        return nil
    }
}

/// Callbacks for every mutation of a client (W3-05), given at client creation. Each is awaited and runs
/// before the matching option hook; each also gets the mutation and the function context.
public struct MutationCacheConfig: Sendable {
    /// Before the mutation function, before the option's `onMutate`. Throwing fails the mutation.
    public var onMutate: (@MainActor @Sendable (
        _ variables: any Sendable, _ mutation: any AnyMutation, _ context: MutationFunctionContext
    ) async throws -> Void)?
    /// After success, before the option's `onSuccess`. Throwing sends the mutation down the error path.
    public var onSuccess: (@MainActor @Sendable (
        _ data: any Sendable, _ variables: any Sendable, _ onMutateResult: (any Sendable)?,
        _ mutation: any AnyMutation, _ context: MutationFunctionContext
    ) async throws -> Void)?
    /// After failure, before the option's `onError`. A throw is reported to the client's `errorHandler`.
    public var onError: (@MainActor @Sendable (
        _ error: any Error, _ variables: any Sendable, _ onMutateResult: (any Sendable)?,
        _ mutation: any AnyMutation, _ context: MutationFunctionContext
    ) async throws -> Void)?
    /// After `onSuccess` / `onError`, before the option's `onSettled`.
    public var onSettled: (@MainActor @Sendable (
        _ data: (any Sendable)?, _ error: (any Error)?, _ variables: any Sendable, _ onMutateResult: (any Sendable)?,
        _ mutation: any AnyMutation, _ context: MutationFunctionContext
    ) async throws -> Void)?

    /// Creates the callbacks; every one is optional.
    public init(
        onMutate: (@MainActor @Sendable (
            _ variables: any Sendable, _ mutation: any AnyMutation, _ context: MutationFunctionContext
        ) async throws -> Void)? = nil,
        onSuccess: (@MainActor @Sendable (
            _ data: any Sendable, _ variables: any Sendable, _ onMutateResult: (any Sendable)?,
            _ mutation: any AnyMutation, _ context: MutationFunctionContext
        ) async throws -> Void)? = nil,
        onError: (@MainActor @Sendable (
            _ error: any Error, _ variables: any Sendable, _ onMutateResult: (any Sendable)?,
            _ mutation: any AnyMutation, _ context: MutationFunctionContext
        ) async throws -> Void)? = nil,
        onSettled: (@MainActor @Sendable (
            _ data: (any Sendable)?, _ error: (any Error)?, _ variables: any Sendable,
            _ onMutateResult: (any Sendable)?, _ mutation: any AnyMutation, _ context: MutationFunctionContext
        ) async throws -> Void)? = nil
    ) {
        self.onMutate = onMutate
        self.onSuccess = onSuccess
        self.onError = onError
        self.onSettled = onSettled
    }
}

/// The type-erased state of a mutation (W3-06), as `mutationState` returns it.
public typealias AnyMutationState = MutationState<any Sendable, any Sendable, any Sendable>
