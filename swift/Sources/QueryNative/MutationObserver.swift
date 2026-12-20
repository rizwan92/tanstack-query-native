import Foundation
import Observation

/// Runs mutations and publishes the state of the latest one. `state` is `@Observable`.
@MainActor
@Observable
public final class MutationObserver<Data: Sendable, Variables: Sendable, Context: Sendable> {
    /// The state of the latest mutation of this observer (`idle` before the first and after `reset()`).
    public private(set) var state = MutationState<Data, Variables, Context>()

    /// The client.
    @ObservationIgnored public let client: QueryClient
    /// The options.
    @ObservationIgnored public private(set) var options: MutationOptions<Data, Variables, Context>
    @ObservationIgnored private var current: CachedMutation<Data, Variables, Context>?
    @ObservationIgnored private var currentListener: Int?
    @ObservationIgnored private let listeners = ListenerSet<MutationState<Data, Variables, Context>>()

    /// Creates a mutation observer.
    public init(client: QueryClient, options: MutationOptions<Data, Variables, Context>) {
        self.client = client
        self.options = options
    }

    /// Replaces the options. A new `mutationKey` resets the observer to `idle`; otherwise a running
    /// mutation uses the new hooks (D22). The next `mutate` uses all the new options.
    public func setOptions(_ options: MutationOptions<Data, Variables, Context>) {
        let keyChanged = options.mutationKey != self.options.mutationKey
        self.options = options
        if keyChanged {
            reset()
        } else if let current, current.state.status == .pending {
            current.updateHooks(from: options)
        }
    }

    /// Calls `listener` with every new state.
    public func subscribe(_ listener: @escaping @MainActor (MutationState<Data, Variables, Context>) -> Void) -> QuerySubscription {
        let id = listeners.add(listener)
        return QuerySubscription { [weak self] in self?.listeners.remove(id) }
    }

    /// The data of the latest run.
    public var data: Data? { state.data }
    /// The error of the latest run.
    public var error: (any Error)? { state.error }
    /// The variables of the latest run.
    public var variables: Variables? { state.variables }
    /// `state.status`.
    public var status: MutationStatus { state.status }
    /// `status == .idle`.
    public var isIdle: Bool { state.isIdle }
    /// `status == .pending`.
    public var isPending: Bool { state.isPending }
    /// `status == .success`.
    public var isSuccess: Bool { state.isSuccess }
    /// `status == .error`.
    public var isError: Bool { state.isError }
    /// Waiting for the network or its scope.
    public var isPaused: Bool { state.isPaused }

    /// Fire and forget. Option hooks run for every call; these per-call callbacks run after them,
    /// and only if this is still the observer's latest call (B44). Errors are only reported; a throwing
    /// per-call callback is ignored.
    public func mutate(
        _ variables: Variables,
        onSuccess: (@MainActor (Data, Variables, Context?) throws -> Void)? = nil,
        onError: (@MainActor (any Error, Variables, Context?) throws -> Void)? = nil,
        onSettled: (@MainActor (Data?, (any Error)?, Variables, Context?) throws -> Void)? = nil
    ) {
        let mutation = start()
        mutation.begin(variables)
        Task {
            do {
                let data = try await mutation.execute(variables)
                guard self.current === mutation else { return }
                let context = mutation.state.context
                try? onSuccess?(data, variables, context)
                try? onSettled?(data, nil, variables, context)
            } catch {
                guard self.current === mutation else { return }
                let context = mutation.state.context
                try? onError?(error, variables, context)
                try? onSettled?(nil, error, variables, context)
            }
        }
    }

    /// Runs the mutation and returns its data or throws its error. Cancelling the caller does not cancel it.
    @discardableResult
    public func mutateAsync(_ variables: Variables) async throws -> Data {
        let mutation = start()
        mutation.begin(variables)
        return try await Task { try await mutation.execute(variables) }.value
    }

    /// Back to `idle`: forgets the latest mutation's data and error (it keeps running if pending).
    public func reset() {
        detach()
        setState(MutationState())
    }

    private func start() -> CachedMutation<Data, Variables, Context> {
        let mutation = client.mutationCache.build(client.resolve(options))
        detach()
        current = mutation
        mutation.observerCount += 1
        currentListener = mutation.addListener { [weak self, weak mutation] in
            guard let self, let mutation, self.current === mutation else { return }
            self.setState(mutation.state)
        }
        return mutation
    }

    private func detach() {
        guard let mutation = current else { return }
        if let id = currentListener { mutation.removeListener(id) }
        currentListener = nil
        current = nil
        mutation.observerCount -= 1
    }

    private func setState(_ newState: MutationState<Data, Variables, Context>) {
        state = newState
        listeners.emit(newState)
    }
}
