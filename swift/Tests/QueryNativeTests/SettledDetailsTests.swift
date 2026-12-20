import XCTest
@testable import QueryNative

/// D18–D31: details settled from the TanStack comparison (SPEC §10).
@MainActor
final class SettledDetailsTests: XCTestCase {
    func test_D18_keyFiltersAreDeepPartialMatches() async {
        let key: QueryKey = ["todos", ["page": 1, "sort": "new"], ["a", "b"]]
        XCTAssertTrue(key.starts(with: ["todos"]))
        XCTAssertTrue(key.starts(with: ["todos", ["sort": "new"]]))
        XCTAssertTrue(key.starts(with: ["todos", [:], ["a"]]))
        XCTAssertFalse(key.starts(with: ["todos", ["sort": "old"]]))
        XCTAssertFalse(key.starts(with: ["todos", ["sort": "new", "extra": 1]]))
        XCTAssertFalse(key.starts(with: ["todos", ["page": 1], ["b"]]))
        XCTAssertFalse(key.starts(with: [["todos"]]))

        let env = TestEnv()
        env.client.setQueryData(["todos", ["page": 1, "sort": "new"]], 1)
        env.client.setQueryData(["todos", ["page": 2, "sort": "new"]], 2)
        env.client.setQueryData(["todos", ["page": 1, "sort": "old"]], 3)
        XCTAssertEqual(env.client.queryCache.findAll(QueryFilters(queryKey: ["todos", ["sort": "new"]])).count, 2)
        XCTAssertEqual(env.client.queryCache.findAll(QueryFilters(queryKey: ["todos", ["page": 1]])).count, 2)
        XCTAssertEqual(
            env.client.queryCache.findAll(QueryFilters(queryKey: ["todos", ["page": 1]], exact: true)).count, 0,
            "exact still means an equal key"
        )

        env.client.setQueryDefaults(["todos", ["sort": "new"]], QueryDefaults(staleTime: .infinite))
        let resolved = env.client.resolve(QueryOptions<Int>(queryKey: ["todos", ["page": 9, "sort": "new"]]))
        XCTAssertEqual(resolved.staleTime.fixedValue, .infinite, "query defaults match by deep partial key")
    }

    func test_D19_maxPagesZeroMeansNoLimit() async {
        let env = TestEnv()
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["pages"], initialPageParam: 1,
            getNextPageParam: { last, _, _, _ in last + 1 },
            getPreviousPageParam: { first, _, _, _ in first - 1 },
            maxPages: 0,
            queryFn: { $0.pageParam }
        ))
        observer.subscribe()
        await waitUntil { observer.result.data?.pages == [1] }
        await observer.fetchNextPage()
        await observer.fetchNextPage()
        await observer.fetchPreviousPage()
        XCTAssertEqual(observer.result.data?.pages, [0, 1, 2, 3])
        XCTAssertEqual(observer.result.data?.pageParams, [0, 1, 2, 3])
    }

    func test_D20_leavingStopsRetriesAndOptInCancels() async {
        let env = TestEnv()
        let counter = Counter()
        let options = QueryOptions<Int>(
            queryKey: ["retry"], queryFn: { _ in
                counter.increment()
                throw TestError()
            }, retry: 10, retryDelay: 50
        )
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(counter.value, 1)
        subscription.cancel()
        await env.advance(500)
        XCTAssertEqual(counter.value, 1, "no retry starts after the last observer left")
        let state = env.client.getQueryState(["retry"], as: Int.self)
        XCTAssertEqual(state?.status, .error)
        XCTAssertEqual(state?.fetchStatus, .idle)

        let again = observer.subscribe()
        await waitUntil { counter.value == 2 }
        again.cancel()

        let latch = Latch()
        var cancelling = QueryOptions<Int>(queryKey: ["cancel"], queryFn: { _ in
            try await latch.wait()
            return 1
        })
        cancelling.cancelOnUnsubscribe = true
        let second = QueryObserver(client: env.client, options: cancelling)
        let sub = second.subscribe()
        await waitUntil { latch.waiterCount == 1 }
        sub.cancel()
        let cancelled = env.client.getQueryState(["cancel"], as: Int.self)
        XCTAssertEqual(cancelled?.status, .pending)
        XCTAssertEqual(cancelled?.fetchStatus, .idle)
        XCTAssertNil(cancelled?.error)
        await waitUntil { latch.waiterCount == 0 }
    }

    func test_D21_throwingErrorPathHookKeepsMutationError() async {
        let env = TestEnv()
        let reported = Recorder<String>()
        env.client.errorHandler = { error in reported.append((error as? TestError)?.message ?? "?") }
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { _, _ in throw TestError("mutation") },
            onError: { _, _, _, _ in throw TestError("onError") },
            onSettled: { _, _, _, _, _ in throw TestError("onSettled") }
        ))
        do {
            _ = try await observer.mutateAsync(1)
            XCTFail("must throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("mutation"))
        }
        XCTAssertEqual((observer.error as? TestError)?.message, "mutation")
        XCTAssertEqual(reported.values, ["onError", "onSettled"])
    }

    func test_D22_setOptionsReachesRunningMutationAndKeyChangeResets() async {
        let env = TestEnv()
        let latch = Latch()
        let calls = Recorder<Int>()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, Int, Void>(
            mutationKey: ["m", 1],
            mutationFn: { _, _ in
                try await latch.wait()
                return "done"
            },
            onSuccess: { _, _, _, _ in calls.append(1) }
        ))
        observer.mutate(1)
        await waitUntil { latch.waiterCount == 1 }
        observer.setOptions(MutationOptions(
            mutationKey: ["m", 1], mutationFn: { _, _ in "other" }, onSuccess: { _, _, _, _ in calls.append(2) }
        ))
        latch.open()
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(calls.values, [2], "the running mutation uses the latest hooks")

        observer.setOptions(MutationOptions(mutationKey: ["m", 2], mutationFn: { _, _ in "other" }))
        XCTAssertTrue(observer.isIdle, "a new mutationKey resets the observer")
        XCTAssertNil(observer.data)
    }

    func test_D24_refetchQueriesWithoutTypeIncludesInactive() async {
        let env = TestEnv()
        let active = Counter()
        let inactive = Counter()
        let disabled = Counter()
        let observer = QueryObserver(
            client: env.client, options: countingOptions(["a"], counter: active, staleTime: .infinite) { $0 }
        )
        observer.subscribe()
        await waitUntil { observer.result.data == 1 }
        await env.client.prefetchQuery(countingOptions(["b"], counter: inactive) { $0 })
        var off = countingOptions(["c"], counter: disabled) { $0 }
        off.enabled = false
        let disabledObserver = QueryObserver(client: env.client, options: off)
        disabledObserver.subscribe()
        env.client.setQueryData(["no-fn"], 1)

        await env.client.refetchQueries()
        XCTAssertEqual(active.value, 2)
        XCTAssertEqual(inactive.value, 2)
        XCTAssertEqual(disabled.value, 0, "queries with only disabled observers are skipped")
        XCTAssertNil(env.client.getQueryState(["no-fn"], as: Int.self)?.error, "no query function: skipped")
    }

    func test_D25_cancelledFetchQueryReturnsPreviousData() async throws {
        let env = TestEnv()
        let latch = Latch()
        env.client.setQueryData(["n"], 1)
        let client = env.client
        let fetch = Task { try await client.fetchQuery(QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            try await latch.wait()
            return 2
        })) }
        await waitUntil { latch.waiterCount == 1 }
        await env.client.cancelQueries(["n"])
        let value = try await fetch.value
        XCTAssertEqual(value, 1, "the caller gets the data the query kept")
        XCTAssertEqual(env.client.getQueryState(["n"], as: Int.self)?.status, .success)
    }

    func test_D26_reconnectResumesMutationsBeforeQueries() async {
        let env = TestEnv()
        let events = Box<[String]>([])
        let queryLatch = Latch()
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["q"], queryFn: { _ in
            events.update { $0.append("query") }
            return 1
        }))
        observer.subscribe()
        await waitUntil { observer.result.data == 1 }
        events.value = []
        env.online.setOnline(false)
        let mutation = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { value, _ in
                events.update { $0.append("mutation-start") }
                try await queryLatch.wait()
                events.update { $0.append("mutation-end") }
                return value
            }
        ))
        mutation.mutate(1)
        XCTAssertTrue(mutation.isPaused)
        env.online.setOnline(true)
        await waitUntil { queryLatch.waiterCount == 1 }
        await settle()
        XCTAssertEqual(events.value, ["mutation-start"], "queries wait for paused mutations")
        queryLatch.open()
        await waitUntil { events.value.count == 3 }
        XCTAssertEqual(events.value, ["mutation-start", "mutation-end", "query"])
    }

    func test_D27_disabledObserverIsNeverStaleAndHasNoTimers() async {
        let env = TestEnv()
        env.client.setQueryData(["d"], 1)
        await env.advance(20)
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(
            queryKey: ["d"], queryFn: { _ in 2 }, enabled: false, staleTime: 10, refetchInterval: 10
        ))
        observer.subscribe()
        await settle()
        XCTAssertFalse(observer.result.isStale)
        XCTAssertFalse(env.client.queryCache.find(["d"])!.isStale, "a query with only disabled observers is fresh")
        XCTAssertEqual(env.clock.sleeperCount, 0, "no interval timer for a disabled observer")

        let empty = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["e"], enabled: false))
        XCTAssertFalse(empty.result.isStale)
    }

    func test_D28_failedBackgroundRefetchMakesDataStale() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["bg"], queryFn: { _ in
                let n = counter.increment()
                if n == 2 { throw TestError() }
                return "data\(n)"
            }, staleTime: 1000
        ))
        observer.subscribe()
        await waitUntil { observer.result.data == "data1" }
        XCTAssertFalse(observer.result.isStale)
        await observer.refetch()
        XCTAssertEqual(observer.result.status, .error)
        XCTAssertEqual(observer.result.data, "data1")
        XCTAssertTrue(observer.result.isStale, "a failed refetch makes the kept data stale")
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await waitUntil { observer.result.data == "data3" }
        XCTAssertEqual(counter.value, 3)
    }

    func test_D29_fetchNextPageWithoutPagesFetchesFirstPage() async {
        let env = TestEnv()
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["first"], initialPageParam: 1,
            getNextPageParam: { last, _, _, _ in last + 1 },
            queryFn: { $0.pageParam }
        ))
        await observer.fetchNextPage()
        let data = env.client.getQueryData(["first"], as: InfiniteData<Int, Int>.self)
        XCTAssertEqual(data?.pages, [1])
        XCTAssertEqual(data?.pageParams, [1])
    }

    func test_D30_keptNativeDifferences() async {
        let env = TestEnv()
        env.client.mount()
        env.client.mount()
        env.client.unmount()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: countingOptions(["n"], counter: counter) { $0 })
        observer.subscribe()
        await waitUntil { observer.result.data == 1 }
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await settle()
        XCTAssertEqual(counter.value, 1, "one unmount stops listening, however many mounts came before")

        let latch = Latch()
        let client = env.client
        let fetch = Task { try await client.fetchQuery(QueryOptions<Int>(queryKey: ["c"], queryFn: { _ in
            try await latch.wait()
            return 1
        })) }
        await waitUntil { latch.waiterCount == 1 }
        await env.client.cancelQueries(["c"])
        XCTAssertNil(env.client.getQueryState(["c"], as: Int.self)?.error, "a cancel never leaves an error")
        _ = try? await fetch.value
    }

    func test_D31_resubscribeDuringFetchReusesIt() async {
        let env = TestEnv()
        let counter = Counter()
        let latch = Latch()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["s"], queryFn: { _ in
            counter.increment()
            try await latch.wait()
            return "data"
        }))
        let first = observer.subscribe()
        await waitUntil { latch.waiterCount == 1 }
        first.cancel()
        let second = observer.subscribe()
        latch.open()
        await waitUntil { observer.result.data == "data" }
        XCTAssertEqual(counter.value, 1)
        second.cancel()
    }

    func test_D32_unobservedQueryIsStaleOnlyWithoutDataOrInvalidated() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }, staleTime: 0))
        let query = env.client.queryCache.find(["k"])!
        await env.advance(1_000)
        XCTAssertFalse(query.isStale, "with data and no observers it is fresh, whatever its staleTime")
        XCTAssertTrue(env.client.queryCache.findAll(QueryFilters(stale: true)).isEmpty)
        await env.client.invalidateQueries(["k"], refetchType: .none)
        XCTAssertTrue(query.isStale)

        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["fresh"], queryFn: { _ in "data" }, staleTime: .infinite
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data == "data" }
        XCTAssertFalse(env.client.queryCache.find(["fresh"])!.isStale, "with observers their staleTime decides")
        subscription.cancel()
    }

    func test_D33_resumePausedMutationsOfflineLeavesThemPaused() async {
        let env = TestEnv()
        let counter = Counter()
        env.online.setOnline(false)
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(mutationFn: { value, _ in
            counter.increment()
            return value
        }))
        observer.mutate(1)
        await env.client.resumePausedMutations()
        XCTAssertTrue(observer.isPaused)
        XCTAssertEqual(counter.value, 0)
        env.online.setOnline(true)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(counter.value, 1)
    }
}
