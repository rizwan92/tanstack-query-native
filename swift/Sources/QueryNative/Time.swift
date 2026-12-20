import Foundation

/// A length of time in milliseconds, or `.infinite`.
public struct QueryDuration: Hashable, Sendable, Comparable, ExpressibleByIntegerLiteral, CustomStringConvertible {
    /// Milliseconds, or `nil` for infinite.
    public let milliseconds: Int64?

    private init(ms: Int64?) { self.milliseconds = ms }

    /// Creates a duration from an integer literal in milliseconds.
    public init(integerLiteral value: Int64) { self.milliseconds = value }

    /// Zero.
    public static let zero = QueryDuration(ms: 0)
    /// Never ends (`staleTime: .infinite` = never stale by time, `gcTime: .infinite` = never removed).
    public static let infinite = QueryDuration(ms: nil)

    /// A duration in milliseconds.
    public static func milliseconds(_ value: Int64) -> QueryDuration { QueryDuration(ms: value) }
    /// A duration in seconds.
    public static func seconds(_ value: Double) -> QueryDuration { QueryDuration(ms: Int64(value * 1000)) }
    /// A duration in minutes.
    public static func minutes(_ value: Double) -> QueryDuration { QueryDuration(ms: Int64(value * 60_000)) }

    /// True for `.infinite`.
    public var isInfinite: Bool { milliseconds == nil }

    /// Orders durations; `.infinite` is the largest.
    public static func < (lhs: QueryDuration, rhs: QueryDuration) -> Bool {
        switch (lhs.milliseconds, rhs.milliseconds) {
        case let (l?, r?): l < r
        case (_?, nil): true
        default: false
        }
    }

    /// W2-15: false for a negative duration (`.infinite` and zero are valid).
    public var isValid: Bool { (milliseconds ?? 0) >= 0 }

    /// Returns `self`; a negative duration is a programmer error (`preconditionFailure`, W2-15).
    func validated(_ name: String) -> QueryDuration {
        guard isValid else { preconditionFailure("\(name) must not be negative, got \(self)") }
        return self
    }

    /// `"<n>ms"` or `"infinite"`.
    public var description: String { milliseconds.map { "\($0)ms" } ?? "infinite" }
}

/// The source of time for a client: wall time in milliseconds and sleeping.
/// Inject a `ManualQueryClock` in tests so they never wait in real time.
public protocol QueryClock: Sendable {
    /// The current time in milliseconds.
    func now() -> Int64
    /// Suspends for `milliseconds`; throws `CancellationError` when the task is cancelled.
    /// Runs on the caller's executor.
    nonisolated(nonsending) func sleep(milliseconds: Int64) async throws
}

/// The real clock: `Date()` for `now()` and `Task.sleep` for `sleep`.
public struct SystemQueryClock: QueryClock {
    /// Creates the system clock.
    public init() {}

    /// Milliseconds since 1970.
    public func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /// Sleeps with `Task.sleep`.
    public nonisolated(nonsending) func sleep(milliseconds: Int64) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, milliseconds)) * 1_000_000)
    }
}

/// A clock that only moves when you call `advance(by:)`. Use it in tests.
public final class ManualQueryClock: QueryClock, @unchecked Sendable {
    private struct Sleeper {
        let wakeAt: Int64
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var current: Int64
    private var sleepers: [Int: Sleeper] = [:]
    private var cancelledEarly: Set<Int> = []
    private var nextID = 0

    /// Creates a clock that starts at `now` milliseconds.
    public init(now: Int64 = 1_000_000) {
        self.current = now
    }

    /// The current manual time.
    public func now() -> Int64 {
        lock.withLock { current }
    }

    /// Number of tasks sleeping on this clock.
    public var sleeperCount: Int {
        lock.withLock { sleepers.count }
    }

    /// Suspends until the clock is advanced past `now() + milliseconds`.
    public nonisolated(nonsending) func sleep(milliseconds: Int64) async throws {
        try Task.checkCancellation()
        if milliseconds <= 0 { return }
        let id: Int = lock.withLock {
            nextID += 1
            return nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let cancelled: Bool = lock.withLock {
                    if cancelledEarly.remove(id) != nil { return true }
                    sleepers[id] = Sleeper(wakeAt: current + milliseconds, continuation: continuation)
                    return false
                }
                if cancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let continuation: CheckedContinuation<Void, any Error>? = lock.withLock {
                if let sleeper = sleepers.removeValue(forKey: id) { return sleeper.continuation }
                cancelledEarly.insert(id)
                return nil
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    /// Moves time forward by `milliseconds`, waking sleepers in time order and letting
    /// main-actor work run between wake-ups (so a repeating timer fires once per period).
    @MainActor
    public func advance(by milliseconds: Int64) async {
        let target = now() + milliseconds
        await Self.settle()
        while let due = popEarliest(notAfter: target) {
            due.forEach { $0.resume() }
            await Self.settle()
        }
        lock.withLock { current = max(current, target) }
        await Self.settle()
    }

    /// Lets queued main-actor work run (a fixed number of `Task.yield()` calls).
    @MainActor
    public static func settle(_ yields: Int = 64) async {
        for _ in 0..<yields { await Task.yield() }
    }

    private func popEarliest(notAfter target: Int64) -> [CheckedContinuation<Void, any Error>]? {
        lock.withLock {
            guard let earliest = sleepers.values.map(\.wakeAt).min(), earliest <= target else { return nil }
            current = max(current, earliest)
            let due = sleepers.filter { $0.value.wakeAt <= earliest }
            for id in due.keys { sleepers.removeValue(forKey: id) }
            return due.sorted { $0.key < $1.key }.map(\.value.continuation)
        }
    }
}
