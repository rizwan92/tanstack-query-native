import Foundation

/// An async sequence of values from an observer (query results, counts).
///
/// Each iteration subscribes on its first `next()` and unsubscribes when the iteration ends:
/// the consuming task is cancelled, or the loop exits (`break`) and the iterator is released.
/// The first value is the current one; after that every change is delivered in order.
public struct QueryStream<Element: Sendable>: AsyncSequence, Sendable {
    private let start: @MainActor @Sendable (_ emit: @escaping @MainActor (Element) -> Void) -> QuerySubscription

    /// Creates a stream. `start` must emit the current value, subscribe, and return the subscription.
    public init(_ start: @escaping @MainActor @Sendable (_ emit: @escaping @MainActor (Element) -> Void) -> QuerySubscription) {
        self.start = start
    }

    /// Creates an iterator; it subscribes on its first `next()`.
    public func makeAsyncIterator() -> Iterator {
        Iterator(start: start)
    }

    /// Iterates a `QueryStream`.
    public struct Iterator: AsyncIteratorProtocol {
        private let start: @MainActor @Sendable (_ emit: @escaping @MainActor (Element) -> Void) -> QuerySubscription
        private var buffer: StreamBuffer<Element>?

        init(start: @escaping @MainActor @Sendable (_ emit: @escaping @MainActor (Element) -> Void) -> QuerySubscription) {
            self.start = start
        }

        /// The next value, or nil when the consuming task is cancelled.
        public mutating func next() async -> Element? {
            if buffer == nil {
                let start = self.start
                buffer = await StreamBuffer.make(start)
            }
            return await buffer?.next()
        }
    }
}

/// Main-actor buffer between an observer and one iterator. Unsubscribes on deinit.
@MainActor
final class StreamBuffer<Element: Sendable> {
    private var pending: [Element] = []
    private var waiter: CheckedContinuation<Element?, Never>?
    private var subscription: QuerySubscription?
    private var finished = false

    private init() {}

    static func make(
        _ start: @MainActor @Sendable (_ emit: @escaping @MainActor (Element) -> Void) -> QuerySubscription
    ) -> StreamBuffer {
        let buffer = StreamBuffer()
        buffer.subscription = start { [weak buffer] value in buffer?.push(value) }
        return buffer
    }

    private func push(_ value: Element) {
        if let waiter {
            self.waiter = nil
            waiter.resume(returning: value)
        } else {
            pending.append(value)
        }
    }

    func next() async -> Element? {
        if !pending.isEmpty { return pending.removeFirst() }
        if finished || Task.isCancelled { return finish() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Element?, Never>) in
                if Task.isCancelled {
                    continuation.resume(returning: finish())
                } else {
                    waiter = continuation
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.waiter?.resume(returning: self.finish())
                self.waiter = nil
            }
        }
    }

    private func finish() -> Element? {
        finished = true
        subscription?.cancel()
        subscription = nil
        return nil
    }

    deinit {
        if let subscription {
            Task { @MainActor in subscription.cancel() }
        }
    }
}
