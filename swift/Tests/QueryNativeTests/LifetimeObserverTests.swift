import XCTest
@testable import QueryNative

/// B14–B23: lifetime, cancellation, network and observer options.
@MainActor
final class LifetimeObserverTests: XCTestCase {
    func test_B14_garbageCollectsAfterGcTime() async {
        let env = TestEnv()
        var options = QueryOptions<Int>(queryKey: ["gc"], queryFn: { _ in 1 }, staleTime: .infinite)
        options.gcTime = .milliseconds(1000)
        let observer = QueryObserver(client: env.client, options: options)
        let first = observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        first.cancel()
        await env.advance(999)
        XCTAssertNotNil(env.client.queryCache.find(["gc"]))

        let second = observer.subscribe()
        await env.advance(5000)
        XCTAssertNotNil(env.client.queryCache.find(["gc"]), "a new observer cancels the timer")

        second.cancel()
        await env.advance(999)
        XCTAssertNotNil(env.client.queryCache.find(["gc"]))
        await env.advance(1)
        XCTAssertNil(env.client.queryCache.find(["gc"]))
    }

    func test_B15_leavingDuringFetchStillCachesResult() async {
        let env = TestEnv()
        let latch = Latch()
        let options = QueryOptions<String>(queryKey: ["slow"], queryFn: { _ in
            try await latch.wait()
            return "done"
        })
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitUntil { latch.waiterCount == 1 }
        subscription.cancel()
        latch.open()
        await waitUntil { env.client.getQueryData(["slow"], as: String.self) == "done" }
        XCTAssertEqual(env.client.getQueryState(["slow"], as: String.self)?.status, .success)
    }

    func test_B16_cancelRestoresPreviousState() async {
        let env = TestEnv()
        let latch = Latch()
        let options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            try await latch.wait()
            return 2
        })
        env.client.setQueryData(["n"], 1)
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        await waitUntil { latch.waiterCount == 1 }
        XCTAssertTrue(observer.result.isFetching)
        await env.client.cancelQueries(["n"])
        XCTAssertEqual(observer.result.data, 1)
        XCTAssertEqual(observer.result.dataUpdatedAt, env.clock.now())
        XCTAssertEqual(observer.result.status, .success)
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        XCTAssertNil(observer.result.error)

        let emptyLatch = Latch()
        let empty = QueryOptions<Int>(queryKey: ["empty"], queryFn: { _ in
            try await emptyLatch.wait()
            return 3
        })
        let client = env.client
        let fetch = Task { try await client.fetchQuery(empty) }
        await waitUntil { emptyLatch.waiterCount == 1 }
        await env.client.cancelQueries(["empty"])
        let state = env.client.getQueryState(["empty"], as: Int.self)
        XCTAssertEqual(state?.status, .pending)
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertNil(state?.error)
        do {
            _ = try await fetch.value
            XCTFail("cancelled fetch must throw CancellationError to its caller")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        latch.open()
        emptyLatch.open()
        await settle()
        XCTAssertEqual(observer.result.data, 1, "a cancelled function's late result is dropped")
    }

    func test_B17_cancelRefetchRestartsOrJoins() async throws {
        let env = TestEnv()
        let counter = Counter()
        let latch = Latch()
        let options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            let n = counter.increment()
            try await latch.wait()
            return n
        })
        env.client.setQueryData(["n"], 0)
        let query = env.client.queryCache.query(["n"], as: Int.self)!
        let resolved = env.client.resolve(options)

        let first = query.fetch(options: resolved)
        await waitUntil { counter.value == 1 }
        let joined = query.fetch(options: resolved, cancelRefetch: false)
        await settle()
        XCTAssertEqual(counter.value, 1, "cancelRefetch false joins the running fetch")

        let restarted = query.fetch(options: resolved, cancelRefetch: true)
        await waitUntil { counter.value == 2 }
        latch.open()
        let restartedValue = try await restarted.value
        let firstValue = try await first.value
        let joinedValue = try await joined.value
        XCTAssertEqual(restartedValue, 2)
        XCTAssertEqual(firstValue, 2, "callers of the cancelled fetch get the new fetch's result")
        XCTAssertEqual(joinedValue, 2)
        XCTAssertEqual(env.client.getQueryData(["n"], as: Int.self), 2)
    }

    func test_B18_offlinePausesAndResumesOnReconnect() async {
        let env = TestEnv()
        let counter = Counter()
        env.online.setOnline(false)
        let observer = QueryObserver(client: env.client, options: countingOptions(["n"], counter: counter) { $0 })
        XCTAssertEqual(observer.result.fetchStatus, .paused)
        observer.subscribe()
        await settle()
        XCTAssertEqual(counter.value, 0)
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertTrue(observer.result.isPaused)
        XCTAssertFalse(observer.result.isLoading)
        env.online.setOnline(true)
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(counter.value, 1)

        let attempts = Counter()
        var retrying = QueryOptions<Int>(queryKey: ["retry"], queryFn: { _ in
            if attempts.increment() == 1 { throw TestError() }
            return 42
        })
        retrying.retry = 1
        retrying.retryDelay = .fixed(.milliseconds(1000))
        let second = QueryObserver(client: env.client, options: retrying)
        second.subscribe()
        await waitUntil { second.result.failureCount == 1 }
        env.online.setOnline(false)
        await env.advance(1000)
        await waitUntil { second.result.isPaused }
        XCTAssertEqual(attempts.value, 1)
        env.online.setOnline(true)
        await waitUntil { second.result.data == 42 }
        XCTAssertEqual(attempts.value, 2)

        var always = countingOptions(["always"], counter: Counter()) { $0 }
        always.networkMode = .always
        env.online.setOnline(false)
        let third = QueryObserver(client: env.client, options: always)
        third.subscribe()
        await waitUntil { third.result.isSuccess }
    }

    func test_B19_initialDataFillsEmptyQuery() async {
        let env = TestEnv()
        let counter = Counter()
        var options = countingOptions(["n"], counter: counter, staleTime: .milliseconds(1000)) { $0 * 100 }
        options.initialData = 5
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        await settle()
        XCTAssertEqual(observer.result.data, 5)
        XCTAssertEqual(observer.result.status, .success)
        XCTAssertFalse(observer.result.isPlaceholderData)
        XCTAssertEqual(counter.value, 0, "fresh initial data is not refetched")
        XCTAssertEqual(env.client.getQueryData(["n"], as: Int.self), 5, "initial data is cached")

        let olderCounter = Counter()
        var older = countingOptions(["old"], counter: olderCounter, staleTime: .milliseconds(1000)) { $0 * 100 }
        older.initialData = 5
        older.initialDataUpdatedAt = .value(env.clock.now() - 2000)
        let olderObserver = QueryObserver(client: env.client, options: older)
        olderObserver.subscribe()
        await waitUntil { olderObserver.result.data == 100 }
        XCTAssertEqual(olderCounter.value, 1)
    }

    func test_B20_placeholderDataIsShownButNotCached() async {
        let env = TestEnv()
        let latch = Latch()
        let options = QueryOptions<String>(queryKey: ["item", 1], queryFn: { context in
            try await latch.wait()
            return "item \(context.queryKey)"
        }, placeholderData: .value("…"))
        let observer = QueryObserver(client: env.client, options: options)
        observer.subscribe()
        XCTAssertEqual(observer.result.data, "…")
        XCTAssertTrue(observer.result.isPlaceholderData)
        XCTAssertTrue(observer.result.isFetching)
        XCTAssertNil(env.client.getQueryData(["item", 1], as: String.self))
        latch.open()
        await waitUntil { observer.result.isPlaceholderData == false }
        XCTAssertEqual(observer.result.data, "item [\"item\", 1]")

        let gate = Latch()
        let keyed = { (id: Int) in
            QueryOptions<String>(queryKey: ["page", .int(id)], queryFn: { _ in
                if id == 2 { try await gate.wait() }
                return "page \(id)"
            }, placeholderData: .keepPreviousData)
        }
        let paged = QueryObserver(client: env.client, options: keyed(1))
        paged.subscribe()
        await waitUntil { paged.result.data == "page 1" }
        paged.setOptions(keyed(2))
        XCTAssertEqual(paged.result.data, "page 1", "previous data kept while the new key loads")
        XCTAssertTrue(paged.result.isPlaceholderData)
        XCTAssertNil(env.client.getQueryData(["page", 2], as: String.self))
        gate.open()
        await waitUntil { paged.result.data == "page 2" }
        XCTAssertFalse(paged.result.isPlaceholderData)
    }

    func test_B21_selectPerObserverSharesOneFetch() async {
        let env = TestEnv()
        let counter = Counter()
        let options = countingOptions(["list"], counter: counter) { _ in ["a", "b", "c"] }
        let all = QueryObserver(client: env.client, options: options)
        let count = QueryObserver(client: env.client, options: options, select: { $0.count })
        all.subscribe()
        count.subscribe()
        await waitUntil { all.result.isSuccess && count.result.isSuccess }
        XCTAssertEqual(all.result.data, ["a", "b", "c"])
        XCTAssertEqual(count.result.data, 3)
        XCTAssertEqual(counter.value, 1)
        XCTAssertEqual(env.client.getQueryData(["list"], as: [String].self), ["a", "b", "c"], "cache keeps raw data")
    }

    func test_B22_changingKeyMovesObserver() async {
        let env = TestEnv()
        let counter = Counter()
        let options = { (id: Int) in
            QueryOptions<String>(queryKey: ["user", .int(id)], queryFn: { _ in
                counter.increment()
                return "user \(id)"
            })
        }
        let observer = QueryObserver(client: env.client, options: options(1))
        observer.subscribe()
        await waitUntil { observer.result.data == "user 1" }
        let old = observer.query
        observer.setOptions(options(2))
        XCTAssertEqual(old.observerCount, 0)
        XCTAssertEqual(observer.query.observerCount, 1)
        XCTAssertTrue(observer.result.isLoading)
        await waitUntil { observer.result.data == "user 2" }
        XCTAssertEqual(counter.value, 2)
    }

    func test_B23_queryDefaultsByKeyPrefix() async {
        let env = TestEnv()
        env.client.setQueryDefaults(["todos"], QueryDefaults(
            queryFn: { context in "todos for \(context.queryKey)" },
            staleTime: .infinite
        ))
        env.client.setQueryDefaults(["todos", "done"], QueryDefaults(staleTime: .milliseconds(10)))
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["todos", 1]))
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(observer.result.data, "todos for [\"todos\", 1]")

        XCTAssertEqual(env.client.resolve(QueryOptions<String>(queryKey: ["todos", 1])).staleTime.fixedValue, .infinite)
        XCTAssertEqual(env.client.resolve(QueryOptions<String>(queryKey: ["todos", "done"])).staleTime.fixedValue, .milliseconds(10))
        XCTAssertEqual(
            env.client.resolve(QueryOptions<String>(queryKey: ["todos", "done"], staleTime: .zero)).staleTime.fixedValue, .zero,
            "options passed to the call win"
        )
        XCTAssertEqual(env.client.resolve(QueryOptions<String>(queryKey: ["other"])).staleTime.fixedValue, .zero)

        let wrongType = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["todos", 2]))
        wrongType.subscribe()
        await waitUntil { wrongType.result.isError }
        XCTAssertTrue(wrongType.result.error is QueryError)
    }

    func test_B14_queryKeepsLargestGcTime() async {
        let env = TestEnv()
        let make = { (gc: Int64) in
            QueryOptions<Int>(queryKey: ["gc"], queryFn: { _ in 1 }, staleTime: .infinite, gcTime: .milliseconds(gc))
        }
        let long = QueryObserver(client: env.client, options: make(10_000))
        let short = QueryObserver(client: env.client, options: make(1000))
        let a = long.subscribe()
        let b = short.subscribe()
        await waitUntil { long.result.isSuccess }
        a.cancel()
        b.cancel()
        await env.advance(1000)
        XCTAssertNotNil(env.client.queryCache.find(["gc"]), "D07: the later, smaller gcTime does not win")
        await env.advance(9000)
        XCTAssertNil(env.client.queryCache.find(["gc"]))
    }

    func test_B16_writesDuringFetchSurviveCancel() async {
        let env = TestEnv()
        let latch = Latch()
        env.client.setQueryData(["n"], 1)
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            try await latch.wait()
            return 2
        }))
        observer.subscribe()
        await waitUntil { latch.waiterCount == 1 }
        env.client.setQueryData(["n"], 5)
        await env.client.cancelQueries(["n"])
        XCTAssertEqual(observer.result.data, 5, "D14: cancelling keeps the current data")
        XCTAssertEqual(observer.result.fetchStatus, .idle)
        XCTAssertEqual(observer.result.status, .success)
        latch.open()
    }

    func test_B17_cancelRefetchCancelsFirstLoad() async throws {
        let env = TestEnv()
        let counter = Counter()
        let latch = Latch()
        let options = QueryOptions<Int>(queryKey: ["first"], queryFn: { _ in
            let n = counter.increment()
            try await latch.wait()
            return n
        })
        let query = env.client.queryCache.build(env.client.resolve(options))
        let first = query.fetch()
        await waitUntil { counter.value == 1 }
        let second = query.fetch(cancelRefetch: true)
        await waitUntil { counter.value == 2 }
        latch.open()
        let firstValue = try await first.value
        let secondValue = try await second.value
        XCTAssertEqual(firstValue, 2, "D14: waiting callers get the replacing fetch's result")
        XCTAssertEqual(secondValue, 2)
    }

    func test_B19_initialDataFillsExistingEmptyQuery() async {
        let env = TestEnv()
        var disabled = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in 9 })
        disabled.enabled = false
        let empty = QueryObserver(client: env.client, options: disabled)
        empty.subscribe()
        XCTAssertTrue(empty.result.isPending)
        var withInitial = disabled
        withInitial.initialData = 3
        let second = QueryObserver(client: env.client, options: withInitial)
        second.subscribe()
        XCTAssertEqual(second.result.data, 3, "D11: initialData fills an existing query with no data")
        XCTAssertEqual(empty.result.data, 3)
    }

    /// `workSleeperCount` leaves out the gc timer, so `waitForSleepers` waits for the query function itself.
    func test_manualClock_workSleepersLeaveOutGcTimers() async {
        let env = TestEnv()
        let clock = env.clock
        let fetch = Task { [client = env.client] in
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
                try await clock.sleep(milliseconds: 10)
                return "data"
            }))
        }
        await waitUntil { clock.sleeperCount == 2 }
        XCTAssertEqual(clock.workSleeperCount, 1, "the query function; the gc timer is housekeeping")
        await env.advance(10)
        _ = try? await fetch.value
        XCTAssertEqual(clock.sleeperCount, 1, "only the gc timer is left")
        XCTAssertEqual(clock.workSleeperCount, 0)
    }
}
