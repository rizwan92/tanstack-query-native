import XCTest
@testable import QueryNative

/// B01–B13: cache, sharing, fetch, status and staleness.
@MainActor
final class QueryCacheFetchTests: XCTestCase {
    func test_B01_sameKeySharesOneEntry() async {
        let env = TestEnv()
        let counter = Counter()
        let options = countingOptions(["todos"], counter: counter) { "data \($0)" }
        let first = QueryObserver(client: env.client, options: options)
        let second = QueryObserver(client: env.client, options: options)
        first.subscribe()
        second.subscribe()
        await waitUntil { first.result.isSuccess && second.result.isSuccess }
        XCTAssertTrue(first.query === second.query)
        XCTAssertEqual(env.client.queryCache.queries.count, 1)
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(first.result.data, "data 1")
        XCTAssertEqual(second.result.data, "data 1")
    }

    func test_B02_deduplicatesConcurrentFetches() async throws {
        let env = TestEnv()
        let counter = Counter()
        let latch = Latch()
        let options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            let n = counter.increment()
            try await latch.wait()
            return n
        })
        let client = env.client
        let a = Task { try await client.fetchQuery(options) }
        let b = Task { try await client.fetchQuery(options) }
        await waitUntil { latch.waiterCount == 1 }
        await settle()
        latch.open()
        let resultA = try await a.value
        let resultB = try await b.value
        XCTAssertEqual(resultA, 1)
        XCTAssertEqual(resultB, 1)
        XCTAssertEqual(counter.value, 1)
    }

    func test_B03_everyWriteReachesAllObservers() async {
        let env = TestEnv()
        let shouldFail = Box(false)
        let options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            if shouldFail.value { throw TestError() }
            return 1
        }, staleTime: .infinite)
        let a = QueryObserver(client: env.client, options: options)
        let b = QueryObserver(client: env.client, options: options)
        let seenA = Recorder<QueryResult<Int>>()
        let seenB = Recorder<QueryResult<Int>>()
        a.subscribe { seenA.append($0) }
        b.subscribe { seenB.append($0) }
        await waitUntil { a.result.data == 1 && b.result.data == 1 }

        env.client.setQueryData(["n"], 2)
        XCTAssertEqual(seenA.last?.data, 2)
        XCTAssertEqual(seenB.last?.data, 2)

        await env.client.invalidateQueries(["n"], refetchType: .none)
        XCTAssertEqual(seenA.last?.isInvalidated, true)
        XCTAssertEqual(seenB.last?.isInvalidated, true)

        shouldFail.value = true
        await a.refetch()
        XCTAssertEqual(seenA.last?.status, .error)
        XCTAssertEqual(seenB.last?.status, .error)

        a.query.reset()
        XCTAssertEqual(seenA.last?.isPending, true)
        XCTAssertEqual(seenB.last?.isPending, true)

        env.client.setQueryData(["n"], 3)
        let countA = seenA.count
        env.client.removeQueries(["n"])
        XCTAssertGreaterThan(seenA.count, countA)
        XCTAssertEqual(seenA.last?.isPending, true)
        XCTAssertEqual(seenB.last?.isPending, true)
    }

    func test_B04_equalDataDoesNotEmitAgain() async {
        let env = TestEnv()
        let options = QueryOptions<[String]>(queryKey: ["list"], queryFn: { _ in ["a"] }, staleTime: .infinite)
        let observer = QueryObserver(client: env.client, options: options)
        let seen = Recorder<QueryResult<[String]>>()
        observer.subscribe { seen.append($0) }
        await waitUntil { observer.result.isSuccess }
        let before = seen.count
        env.client.setQueryData(["list"], ["a"])
        await settle()
        XCTAssertEqual(seen.count, before, "equal data must not emit")
        env.client.setQueryData(["list"], ["a", "b"])
        XCTAssertEqual(seen.count, before + 1)
        XCTAssertEqual(seen.last?.data, ["a", "b"])
    }

    func test_B05_firstObserverLoadsThenSucceeds() async {
        let env = TestEnv()
        let latch = Latch()
        let options = QueryOptions<String>(queryKey: ["user"], queryFn: { _ in
            try await latch.wait()
            return "ada"
        })
        let observer = QueryObserver(client: env.client, options: options)
        XCTAssertTrue(observer.result.isLoading, "optimistic result before subscribing")
        observer.subscribe()
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .fetching)
        XCTAssertTrue(observer.result.isLoading)
        await waitUntil { latch.waiterCount == 1 }
        latch.open()
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(observer.result.data, "ada")
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        XCTAssertFalse(observer.result.isLoading)
        XCTAssertTrue(observer.result.isFetched)
    }

    func test_B06_errorWithAndWithoutData() async {
        let env = TestEnv()
        let shouldFail = Box(true)
        let options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            if shouldFail.value { throw TestError("down") }
            return 7
        })
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        await waitUntil { observer.result.isError }
        XCTAssertNil(observer.result.data)
        XCTAssertEqual(observer.result.error as? TestError, TestError("down"))
        XCTAssertTrue(observer.result.isFetched)

        observer.query.fetch(cancelRefetch: true)
        XCTAssertEqual(observer.result.status, .pending, "D10: fetch start without data is pending")
        XCTAssertNil(observer.result.error, "D10: fetch start clears the error")
        await waitUntil { observer.result.isError }

        shouldFail.value = false
        await observer.refetch()
        XCTAssertEqual(observer.result.data, 7)
        XCTAssertNil(observer.result.error)

        shouldFail.value = true
        await observer.refetch()
        XCTAssertEqual(observer.result.status, .error)
        XCTAssertEqual(observer.result.data, 7, "data is kept after a later error")
        XCTAssertNotNil(observer.result.error)
    }

    func test_B07_retriesWithDelayThenSurfacesError() async {
        let env = TestEnv()
        let counter = Counter()
        var options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            counter.increment()
            throw TestError()
        })
        options.retry = 2
        options.retryDelay = .fixed(.milliseconds(1000))
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        await waitUntil { observer.result.failureCount == 1 }
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertNil(observer.result.error)
        XCTAssertNotNil(observer.result.failureReason)
        XCTAssertEqual(counter.value, 1)

        await env.advance(999)
        XCTAssertEqual(counter.value, 1, "waits the full retry delay")
        await env.advance(1)
        await waitUntil { observer.result.failureCount == 2 }
        XCTAssertEqual(observer.result.status, .pending)

        await env.advance(1000)
        await waitUntil { observer.result.isError }
        XCTAssertEqual(counter.value, 3)
        XCTAssertEqual(observer.result.failureCount, 3)

        XCTAssertEqual(RetryDelay.exponential.milliseconds(attempt: 0, error: TestError()), 1000)
        XCTAssertEqual(RetryDelay.exponential.milliseconds(attempt: 3, error: TestError()), 8000)
        XCTAssertEqual(RetryDelay.exponential.milliseconds(attempt: 10, error: TestError()), 30000)
        let seenCounts = Box<[Int]>([])
        let attempts = Counter()
        var predicateOptions = QueryOptions<Int>(queryKey: ["predicate"], queryFn: { _ in
            attempts.increment()
            throw TestError()
        })
        predicateOptions.retry = .predicate { count, _ in
            seenCounts.update { $0.append(count) }
            return count < 1
        }
        predicateOptions.retryDelay = 0
        let predicateObserver = QueryObserver(client: env.client, options: predicateOptions)
        predicateObserver.subscribe()
        await waitUntil { predicateObserver.result.isError }
        XCTAssertEqual(seenCounts.value, [0, 1], "D01: failures before this one, 0 on the first")
        XCTAssertEqual(attempts.value, 2)
        XCTAssertEqual(predicateObserver.result.failureCount, 2)
    }

    func test_B08_staleByTimeOrInvalidation() async {
        let env = TestEnv()
        env.client.setQueryData(["n"], 1)
        let query = env.client.queryCache.query(["n"], as: Int.self)!
        XCTAssertTrue(query.isStale(staleTime: .zero), "staleTime 0: stale at once")
        XCTAssertFalse(query.isStale(staleTime: .milliseconds(1000)))
        await env.advance(999)
        XCTAssertFalse(query.isStale(staleTime: .milliseconds(1000)))
        await env.advance(1)
        XCTAssertTrue(query.isStale(staleTime: .milliseconds(1000)))

        XCTAssertFalse(query.isStale(staleTime: .infinite))
        await env.advance(10_000_000)
        XCTAssertFalse(query.isStale(staleTime: .infinite))
        query.invalidate()
        XCTAssertTrue(query.isStale(staleTime: .infinite))
    }

    func test_B09_refetchOnMountRule() async {
        let env = TestEnv()
        let counter = Counter()
        func options(_ mount: RefetchTrigger, staleTime: StaleTime) -> QueryOptions<Int> {
            var o = countingOptions(["n"], counter: counter, staleTime: staleTime) { $0 }
            o.refetchOnMount = .value(mount)
            return o
        }
        _ = try? await env.client.fetchQuery(options(.ifStale, staleTime: .zero))
        XCTAssertEqual(counter.value, 1)

        let stale = QueryObserver(client: env.client, options: options(.ifStale, staleTime: .zero))
        stale.subscribe()
        await waitUntil { counter.value == 2 }

        let never = QueryObserver(client: env.client, options: options(.never, staleTime: .zero))
        never.subscribe()
        await settle()
        XCTAssertEqual(counter.value, 2)

        let fresh = QueryObserver(client: env.client, options: options(.ifStale, staleTime: .infinite))
        fresh.subscribe()
        await settle()
        XCTAssertEqual(counter.value, 2, "fresh data is not refetched")

        let always = QueryObserver(client: env.client, options: options(.always, staleTime: .infinite))
        always.subscribe()
        await waitUntil { counter.value == 3 }
    }

    func test_B10_refetchOnFocusAndReconnectForActiveQueries() async {
        let env = TestEnv()
        let active = Counter()
        let inactive = Counter()
        let fresh = Counter()
        let activeObserver = QueryObserver(client: env.client, options: countingOptions(["active"], counter: active) { $0 })
        let freshObserver = QueryObserver(
            client: env.client, options: countingOptions(["fresh"], counter: fresh, staleTime: .infinite) { $0 }
        )
        activeObserver.subscribe()
        freshObserver.subscribe()
        _ = try? await env.client.fetchQuery(countingOptions(["inactive"], counter: inactive) { $0 })
        await waitUntil { active.value == 1 && fresh.value == 1 && inactive.value == 1 }

        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await waitUntil { active.value == 2 }
        await settle()
        XCTAssertEqual(inactive.value, 1, "inactive queries are not refetched on focus")
        XCTAssertEqual(fresh.value, 1, "fresh queries are not refetched on focus")

        env.online.setOnline(false)
        env.online.setOnline(true)
        await waitUntil { active.value == 3 }
        await settle()
        XCTAssertEqual(inactive.value, 1)
        XCTAssertEqual(fresh.value, 1)

        var never = countingOptions(["active"], counter: active) { $0 }
        never.refetchOnFocus = .never
        activeObserver.setOptions(never)
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await settle()
        XCTAssertEqual(active.value, 3)
    }

    func test_B11_disabledNeverFetchesButRefetchDoes() async {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["n"], counter: counter) { $0 }
        options.enabled = false
        let observer = QueryObserver(client: env.client, options: options)
        XCTAssertFalse(observer.result.isFetching)
        observer.subscribe()
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await settle()
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .idle)

        await observer.refetch()
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(observer.result.data, 1)
    }

    func test_B12_refetchIntervalPollsWhileObserved() async {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["poll"], counter: counter, staleTime: .infinite) { $0 }
        options.refetchInterval = .milliseconds(1000)
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitUntil { counter.value == 1 }
        await env.advance(1000)
        await waitUntil { counter.value == 2 }
        await env.advance(1000)
        await waitUntil { counter.value == 3 }
        subscription.cancel()
        await env.advance(5000)
        await settle()
        XCTAssertEqual(counter.value, 3, "polling stops without observers")
    }

    func test_B13_backgroundRefetchKeepsOldData() async {
        let env = TestEnv()
        let version = Box(1)
        let latch = Box<Latch?>(nil)
        let options = QueryOptions<Int>(queryKey: ["v"], queryFn: { _ in
            if let gate = latch.value { try await gate.wait() }
            return version.value
        })
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        await waitUntil { observer.result.data == 1 }

        let gate = Latch()
        latch.value = gate
        version.value = 2
        let refetch = Task { await observer.refetch() }
        await waitUntil { gate.waiterCount == 1 }
        XCTAssertEqual(observer.result.data, 1)
        XCTAssertTrue(observer.result.isRefetching)
        XCTAssertFalse(observer.result.isLoading)
        gate.open()
        _ = await refetch.value
        XCTAssertEqual(observer.result.data, 2)
        XCTAssertFalse(observer.result.isRefetching)
    }

    func test_B12_pollingOnlyWhileFocused() async {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["poll"], counter: counter, staleTime: .infinite) { $0 }
        options.refetchInterval = .milliseconds(1000)
        options.refetchOnFocus = .never
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        await waitUntil { counter.value == 1 }
        env.focus.setFocused(false)
        await env.advance(3000)
        await settle()
        XCTAssertEqual(counter.value, 1, "D06: no polling in the background")
        env.focus.setFocused(true)
        await env.advance(1000)
        await waitUntil { counter.value == 2 }
    }

    func test_B04_setQueryDataCountsAsFetched() async {
        let env = TestEnv()
        var options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in 1 })
        options.enabled = false
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        XCTAssertFalse(observer.result.isFetched)
        env.client.setQueryData(["n"], 5)
        XCTAssertTrue(observer.result.isFetched, "D04: setQueryData counts")
        XCTAssertEqual(env.client.getQueryState(["n"], as: Int.self)?.dataUpdateCount, 1)
    }
}
