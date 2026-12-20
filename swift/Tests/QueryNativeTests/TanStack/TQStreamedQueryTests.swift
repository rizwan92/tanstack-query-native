import XCTest
@testable import QueryNative

// MARK: - Stream test helpers (Wave 6)

/// TanStack `createAsyncNumberGenerator(amount, start)`: yields `start, start + 1, …` with a clock sleep of
/// `delay` ms before each chunk. `ignoresCancellation` models a stream that ignores the abort signal (its sleep
/// is not cancelled); `failure` makes the first `next()` throw.
struct StreamTestNumbers: AsyncSequence, Sendable {
    typealias Element = Int
    let amount: Int
    var start = 0
    let clock: ManualQueryClock
    var delay: Int64 = 50
    var ignoresCancellation = false
    var failure: TestError?

    struct AsyncIterator: AsyncIteratorProtocol {
        var current: Int
        let end: Int
        let source: StreamTestNumbers

        mutating func next() async throws -> Int? {
            if let failure = source.failure { throw failure }
            guard current < end else { return nil }
            if source.ignoresCancellation {
                await streamTestUncancellableSleep(source.clock, source.delay)
            } else {
                try await source.clock.sleep(milliseconds: source.delay)
            }
            defer { current += 1 }
            return current
        }
    }

    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(current: start, end: start + amount, source: self)
    }
}

/// A clock sleep that task cancellation does not end (TanStack's `sleep` ignores the abort signal).
func streamTestUncancellableSleep(_ clock: ManualQueryClock, _ milliseconds: Int64) async {
    await Task { try? await clock.sleep(milliseconds: milliseconds) }.value
}

/// A stream whose every `next()` waits until the test resolves it; it ignores cancellation.
final class StreamTestGate: AsyncSequence, @unchecked Sendable {
    typealias Element = Int
    private let lock = NSLock()
    private var waiting: CheckedContinuation<Int?, Never>?
    let nextCalls = Counter()

    var isWaiting: Bool { lock.withLock { waiting != nil } }

    func resolve(_ value: Int?) {
        let continuation = lock.withLock { () -> CheckedContinuation<Int?, Never>? in
            defer { waiting = nil }
            return waiting
        }
        continuation?.resume(returning: value)
    }

    struct AsyncIterator: AsyncIteratorProtocol {
        let gate: StreamTestGate
        mutating func next() async -> Int? {
            gate.nextCalls.increment()
            return await withCheckedContinuation { continuation in
                gate.lock.withLock { gate.waiting = continuation }
            }
        }
    }

    func makeAsyncIterator() -> AsyncIterator { AsyncIterator(gate: self) }
}

/// Hands out a new `AsyncThrowingStream` per call and keeps its continuation for the test to drive.
final class StreamTestSource<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [AsyncThrowingStream<Element, any Error>.Continuation] = []
    let terminations = Counter()

    var calls: Int { lock.withLock { continuations.count } }
    var latest: AsyncThrowingStream<Element, any Error>.Continuation? { lock.withLock { continuations.last } }

    func make() -> AsyncThrowingStream<Element, any Error> {
        let (stream, continuation) = AsyncThrowingStream<Element, any Error>.makeStream()
        continuation.onTermination = { [terminations] _ in terminations.increment() }
        lock.withLock { continuations.append(continuation) }
        return stream
    }
}

/// Waits for the stream to sleep on the clock, then moves the clock forward by one chunk.
@MainActor
func streamTick(_ env: TestEnv, _ milliseconds: Int64 = 50, sleepers: Int = 1,
                file: StaticString = #filePath, line: UInt = #line) async {
    await waitForSleepers(env.clock, sleepers, file: file, line: line)
    await env.advance(milliseconds)
}

@MainActor
func assertStreamResult<T: Equatable>(
    _ result: QueryResult<T>, _ status: QueryStatus, _ fetchStatus: FetchStatus, _ data: T?,
    file: StaticString = #filePath, line: UInt = #line
) {
    XCTAssertEqual(result.status, status, "status", file: file, line: line)
    XCTAssertEqual(result.fetchStatus, fetchStatus, "fetchStatus", file: file, line: line)
    XCTAssertEqual(result.data, data, "data", file: file, line: line)
}

@MainActor
func assertStreamState<T: Equatable>(
    _ state: QueryState<T>?, _ status: QueryStatus, _ fetchStatus: FetchStatus, _ data: T?,
    file: StaticString = #filePath, line: UInt = #line
) {
    XCTAssertEqual(state?.status, status, "status", file: file, line: line)
    XCTAssertEqual(state?.fetchStatus, fetchStatus, "fetchStatus", file: file, line: line)
    XCTAssertEqual(state?.data, data, "data", file: file, line: line)
}

// MARK: - Ports of TanStack `streamedQuery.test.tsx`

/// Wave 6 ports of TanStack `streamedQuery.test.tsx`. The stream is any `AsyncSequence`; TanStack's
/// `advanceTimersByTimeAsync(50)` is one `streamTick` (wait for the stream to sleep, then advance the clock).
/// TanStack aborts a stream only when it reads `context.signal`; Swift cancellation always reaches the stream,
/// so "the stream ignores the signal" is a stream whose sleeps ignore cancellation.
@MainActor
final class TQStreamedQueryTests: XCTestCase {
    private func numbers(
        _ env: TestEnv, _ amount: Int, start: Int = 0, ignoresCancellation: Bool = false
    ) -> StreamTestNumbers {
        StreamTestNumbers(amount: amount, start: start, clock: env.clock, ignoresCancellation: ignoresCancellation)
    }

    func test_TQ_streamedQuery_1_streamsDataFromAnAsyncSequence() async {
        let env = TestEnv()
        let stream = numbers(env, 3)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream })
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await waitUntil { observer.result.data == [0] }
        assertStreamResult(observer.result, .success, .fetching, [0])
        await streamTick(env)
        await waitUntil { observer.result.data == [0, 1] }
        assertStreamResult(observer.result, .success, .fetching, [0, 1])
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0, 1, 2])
        subscription.cancel()
    }

    func test_TQ_streamedQuery_2_arrayChunksAreKeptAsItems() async {
        let env = TestEnv()
        let stream = numbers(env, 3)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[[Int]]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream.map { [$0, $0] } })
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await waitUntil { observer.result.data == [[0, 0]] }
        assertStreamResult(observer.result, .success, .fetching, [[0, 0]])
        await streamTick(env)
        await waitUntil { observer.result.data?.count == 2 }
        assertStreamResult(observer.result, .success, .fetching, [[0, 0], [1, 1]])
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [[0, 0], [1, 1], [2, 2]])
        subscription.cancel()
    }

    func test_TQ_streamedQuery_3_emptyStreamEndsWithEmptyList() async {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in AsyncStream<Int> { $0.finish() } })
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [])
        subscription.cancel()
    }

    func test_TQ_streamedQuery_4_resetOnRefetch() async {
        let env = TestEnv()
        let stream = numbers(env, 2)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream })
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0, 1])

        let refetch = Task { await observer.refetch() }
        await waitUntil { observer.result.status == .pending }
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await waitUntil { observer.result.data == [0] }
        assertStreamResult(observer.result, .success, .fetching, [0])
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0, 1])
        _ = await refetch.value
        subscription.cancel()
    }

    func test_TQ_streamedQuery_5_refetchModeAppend() async {
        let env = TestEnv()
        let stream = numbers(env, 2)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream }, refetchMode: .append)
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0, 1])

        let refetch = Task { await observer.refetch() }
        await waitForSleepers(env.clock, 1)
        assertStreamResult(observer.result, .success, .fetching, [0, 1])
        await env.advance(50)
        await waitUntil { observer.result.data == [0, 1, 0] }
        assertStreamResult(observer.result, .success, .fetching, [0, 1, 0])
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0, 1, 0, 1])
        _ = await refetch.value
        subscription.cancel()
    }

    func test_TQ_streamedQuery_6_refetchModeReplace() async {
        let env = TestEnv()
        let offset = Box(0)
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"],
            queryFn: streamedQuery(
                streamFn: { _ in StreamTestNumbers(amount: 2, start: offset.value, clock: clock) },
                refetchMode: .replace
            )
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0, 1])

        offset.value = 100
        let refetch = Task { await observer.refetch() }
        await waitForSleepers(env.clock, 1)
        assertStreamResult(observer.result, .success, .fetching, [0, 1])
        await env.advance(50)
        await waitForSleepers(env.clock, 1) // the first new chunk was collected
        assertStreamResult(observer.result, .success, .fetching, [0, 1])
        await env.advance(50)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [100, 101])
        _ = await refetch.value
        subscription.cancel()
    }

    func test_TQ_streamedQuery_7_refetchCancelsRunningStream() async {
        let env = TestEnv()
        let stream = numbers(env, 3)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream }, refetchMode: .append)
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.data == [0, 1] }
        assertStreamResult(observer.result, .success, .fetching, [0, 1])

        let refetch = Task { await observer.refetch() }
        await settle() // the refetch cancels the running stream (its sleep ends) and starts a new one
        await waitForSleepers(env.clock, 1)
        assertStreamResult(observer.result, .success, .fetching, [0, 1])
        await env.advance(50)
        await waitUntil { observer.result.data == [0, 1, 0] }
        assertStreamResult(observer.result, .success, .fetching, [0, 1, 0])
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0, 1, 0, 1, 2])
        _ = await refetch.value
        subscription.cancel()
    }

    /// TanStack aborts on unsubscribe when the stream reads the signal; here that is `cancelOnUnsubscribe` (D20).
    func test_TQ_streamedQuery_8_cancelOnUnsubscribeStopsStream() async {
        let env = TestEnv()
        let stream = numbers(env, 3)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream }), cancelOnUnsubscribe: true
        ))
        let subscription = observer.subscribe()
        assertStreamState(env.client.getQueryState(["k"], as: [Int].self), .pending, .fetching, nil)
        await streamTick(env)
        await waitUntil { env.client.getQueryData(["k"], as: [Int].self) == [0] }
        assertStreamState(env.client.getQueryState(["k"], as: [Int].self), .success, .fetching, [0])

        subscription.cancel()
        await env.advance(10)
        assertStreamState(env.client.getQueryState(["k"], as: [Int].self), .success, .idle, [0])
        await env.advance(100)
        assertStreamState(env.client.getQueryState(["k"], as: [Int].self), .success, .idle, [0])
    }

    /// Without `cancelOnUnsubscribe` (the default, D20) the stream keeps running after the last observer leaves.
    func test_TQ_streamedQuery_9_streamContinuesAfterUnsubscribeByDefault() async {
        let env = TestEnv()
        let stream = numbers(env, 3)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream })
        ))
        let subscription = observer.subscribe()
        assertStreamState(env.client.getQueryState(["k"], as: [Int].self), .pending, .fetching, nil)
        await streamTick(env)
        await waitUntil { env.client.getQueryData(["k"], as: [Int].self) == [0] }
        assertStreamState(env.client.getQueryState(["k"], as: [Int].self), .success, .fetching, [0])

        subscription.cancel()
        await streamTick(env)
        await waitUntil { env.client.getQueryData(["k"], as: [Int].self) == [0, 1] }
        assertStreamState(env.client.getQueryState(["k"], as: [Int].self), .success, .fetching, [0, 1])
    }

    /// With TanStack's pass-through `persister` (W5-04): cancelling stops the writes through the wrapper too.
    func test_TQ_streamedQuery_10_explicitCancelStopsAppendWritesWhenStreamIgnoresCancellation() async {
        await explicitCancelStopsWrites(.append, expected: [99, 0])
    }

    func test_TQ_streamedQuery_10_explicitCancelStopsReplaceWritesWhenStreamIgnoresCancellation() async {
        await explicitCancelStopsWrites(.replace, expected: [99])
    }

    private func explicitCancelStopsWrites(_ mode: StreamRefetchMode, expected: [Int]) async {
        let env = TestEnv()
        env.client.setQueryData(["k"], [99])
        let stream = numbers(env, 3, ignoresCancellation: true)
        var options = QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in stream }, refetchMode: mode)
        )
        options.persister = { queryFn, context in try await queryFn(context) }
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await streamTick(env)
        await waitForSleepers(env.clock, 1) // the first chunk was handled
        await env.client.cancelQueries(["k"])
        let cancelled = env.client.getQueryData(["k"], as: [Int].self)
        XCTAssertEqual(cancelled, expected)

        for _ in 0..<3 { await env.advance(50) }
        await settle()
        XCTAssertEqual(env.client.getQueryData(["k"], as: [Int].self), cancelled)
        XCTAssertEqual(env.client.getQueryState(["k"], as: [Int].self)?.fetchStatus, .idle)
        subscription.cancel()
    }

    func test_TQ_streamedQuery_11_nonStreamedReplacementSurvivesOldStream() async {
        let env = TestEnv()
        let stream = numbers(env, 3, ignoresCancellation: true)
        let inner: @Sendable (QueryFunctionContext) async throws -> [Int] = streamedQuery(streamFn: { _ in stream })
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: { context in try await inner(context) }
        ))
        let subscription = observer.subscribe()
        await streamTick(env)
        await waitUntil { observer.result.data == [0] }
        observer.setOptions(QueryOptions<[Int]>(queryKey: ["k"], queryFn: { _ in [100] }))
        await observer.refetch()
        for _ in 0..<3 { await env.advance(50) }
        await settle()
        XCTAssertEqual(env.client.getQueryData(["k"], as: [Int].self), [100])
        subscription.cancel()
    }

    func test_TQ_streamedQuery_12_newStreamSurvivesOldStream() async {
        let env = TestEnv()
        let offset = Box(0)
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"],
            queryFn: streamedQuery(streamFn: { _ in
                let start = offset.update { value -> Int in
                    defer { value += 100 }
                    return value
                }
                return StreamTestNumbers(amount: 3, start: start, clock: clock, ignoresCancellation: true)
            })
        ))
        let subscription = observer.subscribe()
        await streamTick(env)
        await waitUntil { observer.result.data == [0] }
        let refetch = Task { await observer.refetch() }
        await settle()
        await streamTick(env, sleepers: 2) // the old stream (ignores cancellation) and the new one
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        XCTAssertEqual(env.client.getQueryData(["k"], as: [Int].self), [100, 101, 102])
        _ = await refetch.value
        subscription.cancel()
    }

    func test_TQ_streamedQuery_13_chunkQueuedJustBeforeCancellationIsIgnored() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], [99])
        let gate = StreamTestGate()
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in gate }, refetchMode: .append)
        ))
        let subscription = observer.subscribe()
        await waitUntil { gate.isWaiting }
        gate.resolve(1)
        await env.client.cancelQueries(["k"])
        await settle()
        XCTAssertEqual(env.client.getQueryData(["k"], as: [Int].self), [99])
        XCTAssertEqual(gate.nextCalls.value, 1)
        subscription.cancel()
    }

    /// The `persister` case of this row is SKIPPED (needs Wave 5 persister).
    func test_TQ_streamedQuery_14_noStreamStartsAfterCancellationDuringDelayedQueryFn() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], [99])
        let streamCalls = Counter()
        let clock = env.clock
        let inner: @Sendable (QueryFunctionContext) async throws -> [Int] = streamedQuery(streamFn: { _ in
            streamCalls.increment()
            return StreamTestNumbers(amount: 1, clock: clock)
        })
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"], queryFn: { context in
                await streamTestUncancellableSleep(clock, 50)
                return try await inner(context)
            }
        ))
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.client.cancelQueries(["k"])
        env.client.setQueryData(["k"], [100])
        await env.advance(100)
        await settle()
        XCTAssertEqual(streamCalls.value, 0)
        XCTAssertEqual(env.client.getQueryData(["k"], as: [Int].self), [100])
        subscription.cancel()
    }

    /// The delay is in the `persister` (W5-04): it wraps the streamed query function, which checks for
    /// cancellation before it starts the stream.
    func test_TQ_streamedQuery_14_noStreamStartsAfterCancellationDuringDelayedPersister() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], [99])
        let streamCalls = Counter()
        let clock = env.clock
        var options = QueryOptions<[Int]>(queryKey: ["k"], queryFn: streamedQuery(streamFn: { _ in
            streamCalls.increment()
            return StreamTestNumbers(amount: 1, clock: clock)
        }))
        options.persister = { queryFn, context in
            await streamTestUncancellableSleep(clock, 50)
            return try await queryFn(context)
        }
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.client.cancelQueries(["k"])
        env.client.setQueryData(["k"], [100])
        await env.advance(100)
        await settle()
        XCTAssertEqual(streamCalls.value, 0)
        XCTAssertEqual(env.client.getQueryData(["k"], as: [Int].self), [100])
        subscription.cancel()
    }

    func test_TQ_streamedQuery_16_customReducer() async {
        let env = TestEnv()
        let stream = numbers(env, 2)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int: Bool]>(
            queryKey: ["k"],
            queryFn: streamedQuery(
                streamFn: { _ in stream },
                reducer: { accumulated, chunk in accumulated.merging([chunk: true]) { $1 } },
                initialValue: [:]
            )
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0: true, 1: true])
        subscription.cancel()
    }

    func test_TQ_streamedQuery_17_customReducerWithInitialValue() async {
        let env = TestEnv()
        let stream = numbers(env, 2)
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int: Bool]>(
            queryKey: ["k"],
            queryFn: streamedQuery(
                streamFn: { _ in stream },
                reducer: { accumulated, chunk in accumulated.merging([chunk: true]) { $1 } },
                initialValue: [10: true, 11: true]
            )
        ))
        let subscription = observer.subscribe()
        assertStreamResult(observer.result, .pending, .fetching, nil)
        await streamTick(env)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [10: true, 11: true, 0: true, 1: true])
        subscription.cancel()
    }

    func test_TQ_streamedQuery_18_reducerMayReturnNil() async throws {
        let env = TestEnv()
        let data = try await env.client.fetchQuery(QueryOptions<String?>(
            queryKey: ["k"],
            queryFn: streamedQuery(
                streamFn: { _ in AsyncStream<Int> { $0.yield(1); $0.finish() } },
                reducer: { (_: String?, _: Int) -> String? in nil },
                initialValue: "initial"
            )
        ))
        XCTAssertNil(data)
        let state = env.client.getQueryState(["k"], as: String?.self)
        XCTAssertEqual(state?.status, .success)
        let stored: String?? = state?.data
        XCTAssertEqual(stored, .some(nil), "the cache holds a nil value, not no data")
    }

    func test_TQ_streamedQuery_19_resetRefetchErrorKeepsInitialData() async {
        let env = TestEnv()
        let shouldError = Box(false)
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<[String]>(
            queryKey: ["k"],
            queryFn: streamedQuery(streamFn: { _ in
                StreamTestNumbers(
                    amount: 1, clock: clock, delay: 0, failure: shouldError.value ? TestError("stream failed") : nil
                ).map { String($0) }
            }, refetchMode: .reset),
            retry: 0,
            initialData: .value(["initial"])
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, ["initial", "0"])

        shouldError.value = true
        let result = await observer.refetch()
        XCTAssertEqual(result.status, .error)
        XCTAssertEqual(result.error as? TestError, TestError("stream failed"))
        XCTAssertEqual(result.data, ["initial"])
        assertStreamResult(observer.result, .error, .idle, ["initial"])
        XCTAssertEqual(observer.result.error as? TestError, TestError("stream failed"))
        subscription.cancel()
    }

    func test_TQ_streamedQuery_20_fetchAfterInitialErrorIsResetRefetch() async {
        let env = TestEnv()
        let shouldError = Box(true)
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"],
            queryFn: streamedQuery(streamFn: { _ in
                StreamTestNumbers(amount: 1, clock: clock, failure: shouldError.value ? TestError("stream failed") : nil)
            }, refetchMode: .reset),
            retry: 0
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isError }
        assertStreamResult(observer.result, .error, .idle, nil)
        XCTAssertEqual(observer.result.error as? TestError, TestError("stream failed"))

        shouldError.value = false
        let refetch = Task { await observer.refetch() }
        await waitUntil { observer.result.fetchStatus == .fetching }
        assertStreamResult(observer.result, .pending, .fetching, nil)
        XCTAssertNil(observer.result.error)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [0])
        XCTAssertNil(observer.result.error)
        _ = await refetch.value
        subscription.cancel()
    }

    func test_TQ_streamedQuery_21_resetToInitialDataOnRefetchAfterInitialError() async {
        let env = TestEnv()
        let shouldError = Box(true)
        let clock = env.clock
        let observer = QueryObserver(client: env.client, options: QueryOptions<[String]>(
            queryKey: ["k"],
            queryFn: streamedQuery(streamFn: { _ in
                StreamTestNumbers(amount: 1, clock: clock, failure: shouldError.value ? TestError("stream failed") : nil)
                    .map { String($0) }
            }, refetchMode: .reset),
            retry: 0,
            initialData: .value(["initial"])
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isError }
        assertStreamResult(observer.result, .error, .idle, ["initial"])
        XCTAssertEqual(observer.result.error as? TestError, TestError("stream failed"))

        shouldError.value = false
        let refetch = Task { await observer.refetch() }
        await waitUntil { observer.result.isSuccess }
        assertStreamResult(observer.result, .success, .fetching, ["initial"])
        XCTAssertNil(observer.result.error)
        await streamTick(env)
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, ["initial", "0"])
        XCTAssertNil(observer.result.error)
        _ = await refetch.value
        subscription.cancel()
    }

    func test_TQ_streamedQuery_22_replaceDoesNotCallReducerTwice() async {
        let env = TestEnv()
        let reduced = Box<[Int]>([])
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"],
            queryFn: streamedQuery(
                streamFn: { _ in AsyncStream<Int> { for value in [1, 2, 3] { $0.yield(value) }; $0.finish() } },
                refetchMode: .replace,
                reducer: { accumulated, chunk in
                    reduced.update { $0.append(chunk) }
                    return accumulated + [chunk]
                },
                initialValue: []
            )
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.fetchStatus == .idle }
        XCTAssertEqual(reduced.value, [1, 2, 3])
        XCTAssertEqual(observer.result.data, [1, 2, 3])

        await observer.refetch()
        XCTAssertEqual(reduced.value, [1, 2, 3, 1, 2, 3])
        XCTAssertEqual(observer.result.data, [1, 2, 3])
        subscription.cancel()
    }
}
