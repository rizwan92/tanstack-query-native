import Observation
import XCTest
@testable import QueryNative

/// B24–B32: client methods and filters.
@MainActor
final class ClientMethodTests: XCTestCase {
    func test_B24_getQueryDataNeverFetches() async {
        let env = TestEnv()
        XCTAssertNil(env.client.getQueryData(["n"], as: Int.self))
        XCTAssertNil(env.client.queryCache.find(["n"]), "reading does not create a query")
        env.client.setQueryData(["n"], 3)
        XCTAssertEqual(env.client.getQueryData(["n"], as: Int.self), 3)
        XCTAssertNil(env.client.getQueryData(["n"], as: String.self), "another type reads nil")
    }

    func test_B25_setQueryDataKeepsAGivenFetchTime() async throws {
        let env = TestEnv()
        await env.advance(60_000)
        let fetched = env.clock.now() - 45_000
        env.client.setQueryData(["kept"], 7, updatedAt: fetched)
        XCTAssertEqual(env.client.getQueryState(["kept"], as: Int.self)?.dataUpdatedAt, fetched)

        // The copy is judged by its own fetch time: 45 s old is stale for a 30 s staleTime, 5 s old is fresh.
        let counter = Counter()
        let options = countingOptions(["kept"], counter: counter, staleTime: .milliseconds(30_000)) { _ in 8 }
        let refetched = try await env.client.fetchQuery(options)
        XCTAssertEqual(refetched, 8)
        XCTAssertEqual(counter.value, 1)

        env.client.setQueryData(["kept"], 7, updatedAt: env.clock.now() - 5_000)
        let reused = try await env.client.fetchQuery(options)
        XCTAssertEqual(reused, 7, "a recent kept copy is fresh")
        XCTAssertEqual(counter.value, 1)

        env.client.setQueriesData(QueryFilters(queryKey: ["kept"]), as: Int.self, updatedAt: env.clock.now() - 5_000) { _ in 9 }
        XCTAssertEqual(env.client.getQueryState(["kept"], as: Int.self)?.dataUpdatedAt, env.clock.now() - 5_000)
    }

    func test_B25_setQueryDataWritesNow() async {
        let env = TestEnv()
        env.client.setQueryData(["n"], as: Int.self) { old in
            XCTAssertNil(old)
            return 1
        }
        let state = env.client.getQueryState(["n"], as: Int.self)
        XCTAssertEqual(state?.status, .success)
        XCTAssertEqual(state?.dataUpdatedAt, env.clock.now())

        let failing = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            throw TestError()
        }))
        failing.subscribe()
        await waitUntil { failing.result.isError }
        await env.client.invalidateQueries(["n"], refetchType: .none)
        XCTAssertTrue(failing.result.isInvalidated)

        await env.advance(500)
        let written = env.client.setQueryData(["n"], as: Int.self) { ($0 ?? 0) + 10 }
        XCTAssertEqual(written, 11)
        let after = env.client.getQueryState(["n"], as: Int.self)!
        XCTAssertEqual(after.data, 11)
        XCTAssertEqual(after.status, .success)
        XCTAssertNil(after.error)
        XCTAssertFalse(after.isInvalidated)
        XCTAssertEqual(after.dataUpdatedAt, env.clock.now())

        let unchanged = env.client.setQueryData(["n"], as: Int.self) { _ in nil }
        XCTAssertNil(unchanged)
        XCTAssertEqual(env.client.getQueryData(["n"], as: Int.self), 11)
        env.client.setQueryData(["missing"], as: Int.self) { _ in nil }
        XCTAssertNil(env.client.queryCache.find(["missing"]), "returning nil does not create a query")
    }

    func test_B26_fetchPrefetchAndEnsure() async throws {
        let env = TestEnv()
        let counter = Counter()
        let fresh = countingOptions(["n"], counter: counter, staleTime: .milliseconds(1000)) { $0 }
        let first = try await env.client.fetchQuery(fresh)
        XCTAssertEqual(first, 1)
        let cached = try await env.client.fetchQuery(fresh)
        XCTAssertEqual(cached, 1, "fresh data is returned without fetching")
        XCTAssertEqual(counter.value, 1)

        await env.advance(1000)
        let refetched = try await env.client.fetchQuery(fresh)
        XCTAssertEqual(refetched, 2)

        await env.advance(5000)
        let ensured = try await env.client.ensureQueryData(fresh)
        XCTAssertEqual(ensured, 2, "ensureQueryData returns stale data without fetching")
        XCTAssertEqual(counter.value, 2)

        let failing = QueryOptions<Int>(queryKey: ["fail"], queryFn: { _ in throw TestError("nope") })
        do {
            _ = try await env.client.fetchQuery(failing)
            XCTFail("fetchQuery must throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("nope"))
        }
        await env.client.prefetchQuery(failing)
        await env.client.prefetchQuery(countingOptions(["pre"], counter: counter) { $0 })
        XCTAssertEqual(env.client.getQueryData(["pre"], as: Int.self), 3)

        let ensuredNew = try await env.client.ensureQueryData(countingOptions(["new"], counter: counter) { $0 })
        XCTAssertEqual(ensuredNew, 4)
    }

    func test_B27_invalidateMarksAndRefetchesActive() async {
        let env = TestEnv()
        let active = Counter()
        let inactive = Counter()
        let observer = QueryObserver(
            client: env.client, options: countingOptions(["todos", 1], counter: active, staleTime: .infinite) { $0 }
        )
        observer.subscribe()
        await waitUntil { observer.result.data == 1 }
        await env.client.prefetchQuery(countingOptions(["todos", 2], counter: inactive, staleTime: .infinite) { $0 })
        env.client.setQueryData(["other"], 0)

        await env.client.invalidateQueries(["todos"])
        XCTAssertEqual(observer.result.data, 2, "returns after the active refetch finished")
        XCTAssertFalse(observer.result.isInvalidated)
        XCTAssertEqual(inactive.value, 1, "inactive queries are only marked")
        XCTAssertEqual(env.client.queryCache.find(["todos", 2])?.isInvalidated, true)
        XCTAssertEqual(env.client.queryCache.find(["other"])?.isInvalidated, false)

        await env.client.invalidateQueries(["todos"], refetchType: .none)
        XCTAssertEqual(active.value, 2)
        XCTAssertTrue(observer.result.isInvalidated)

        await env.client.invalidateQueries(["todos"], refetchType: .inactive)
        XCTAssertEqual(active.value, 2)
        XCTAssertEqual(inactive.value, 2)

        await env.client.invalidateQueries(["todos"], refetchType: .all)
        XCTAssertEqual(active.value, 3)
        XCTAssertEqual(inactive.value, 3)
    }

    func test_B28_refetchQueriesDoesNotInvalidate() async {
        let env = TestEnv()
        let active = Counter()
        let inactive = Counter()
        let observer = QueryObserver(
            client: env.client, options: countingOptions(["a"], counter: active, staleTime: .infinite) { $0 }
        )
        observer.subscribe()
        await waitUntil { observer.result.data == 1 }
        await env.client.prefetchQuery(countingOptions(["b"], counter: inactive, staleTime: .infinite) { $0 })

        await env.client.refetchQueries(QueryFilters(type: .active))
        XCTAssertEqual(active.value, 2)
        XCTAssertEqual(inactive.value, 1, "type active skips inactive queries")
        XCTAssertFalse(observer.result.isInvalidated)
        XCTAssertFalse(observer.result.isStale)

        await env.client.refetchQueries()
        XCTAssertEqual(active.value, 3, "no type refetches active and inactive (D24)")
        XCTAssertEqual(inactive.value, 2)
    }

    func test_B29_removeQueriesDropsFromCache() async {
        let env = TestEnv()
        env.client.setQueryData(["a", 1], 1)
        env.client.setQueryData(["a", 2], 2)
        env.client.setQueryData(["b"], 3)
        env.client.removeQueries(["a"])
        XCTAssertNil(env.client.queryCache.find(["a", 1]))
        XCTAssertNil(env.client.queryCache.find(["a", 2]))
        XCTAssertEqual(env.client.getQueryData(["b"], as: Int.self), 3)

        let latch = Latch()
        let options = QueryOptions<Int>(queryKey: ["c"], queryFn: { _ in
            try await latch.wait()
            return 9
        }, initialData: 1)
        var disabled = options
        disabled.enabled = false
        let observer = QueryObserver(client: env.client, options: disabled)
        observer.subscribe()
        XCTAssertEqual(observer.result.data, 1)
        env.client.removeQueries(["c"], exact: true)
        XCTAssertNotNil(env.client.queryCache.find(["c"]), "the observer re-created a fresh query")
        XCTAssertEqual(observer.result.data, 1, "fresh query starts from initialData")
        latch.open()
    }

    func test_B30_resetQueriesRestoresInitialState() async {
        let env = TestEnv()
        let counter = Counter()
        var withInitial = countingOptions(["i"], counter: counter, staleTime: .infinite) { $0 * 10 }
        withInitial.initialData = 1
        let observer = QueryObserver(client: env.client, options: withInitial)
        observer.subscribe()
        env.client.setQueryData(["i"], 99)
        XCTAssertEqual(observer.result.data, 99)

        await env.client.resetQueries(["i"])
        XCTAssertEqual(counter.value, 1, "active queries are refetched after reset")
        XCTAssertEqual(observer.result.data, 10)

        env.client.setQueryData(["p"], 5)
        await env.client.resetQueries(["p"])
        let state = env.client.getQueryState(["p"], as: Int.self)
        XCTAssertEqual(state?.status, .pending)
        XCTAssertNil(state?.data)
        XCTAssertEqual(state?.fetchStatus, .idle, "inactive queries are not refetched")
    }

    func test_B31_filtersCombineConditions() async {
        let env = TestEnv()
        let observer = QueryObserver(
            client: env.client, options: QueryOptions<Int>(queryKey: ["todo", 1], queryFn: { _ in 1 }, staleTime: .infinite)
        )
        observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        env.client.setQueryData(["todo", 2], 2)
        env.client.setQueryData(["todo"], 0)
        env.client.setQueryData(["user"], 0)
        let cache = env.client.queryCache
        func keys(_ filters: QueryFilters) -> Set<QueryKey> {
            Set(cache.findAll(filters).map(\.queryKey))
        }
        XCTAssertEqual(keys(QueryFilters(queryKey: ["todo"])), [["todo"], ["todo", 1], ["todo", 2]])
        XCTAssertEqual(keys(QueryFilters(queryKey: ["todo"], exact: true)), [["todo"]])
        XCTAssertEqual(keys(QueryFilters(queryKey: ["todo"], type: .active)), [["todo", 1]])
        XCTAssertEqual(keys(QueryFilters(queryKey: ["todo"], type: .inactive)), [["todo"], ["todo", 2]])
        XCTAssertEqual(keys(QueryFilters(queryKey: ["todo"], stale: false)), [["todo"], ["todo", 1], ["todo", 2]],
                       "unobserved queries with data are fresh until invalidated (D32)")
        await env.client.invalidateQueries(["user"], refetchType: .none)
        XCTAssertEqual(keys(QueryFilters(stale: true, predicate: { $0.queryKey.parts.count == 1 })), [["user"]])
        XCTAssertEqual(keys(QueryFilters(queryKey: ["todo"], type: .inactive, predicate: { $0.queryKey.parts.count == 2 })), [["todo", 2]])

        XCTAssertEqual(QueryKey("todo", 1), ["todo", 1])
        XCTAssertEqual(QueryKey([.map(["a": 1, "b": "x"])]), QueryKey([.map(["b": "x", "a": 1])]), "map order does not matter")
        XCTAssertNotEqual(QueryKey("todo", 1), ["todo", "1"])
    }

    func test_B32_isFetchingAndIsMutatingAreObservableCounts() async {
        let env = TestEnv()
        let latch = Latch()
        let client = env.client
        XCTAssertEqual(client.isFetching(), 0)
        let changed = Box(false)
        withObservationTracking {
            _ = client.isFetching()
        } onChange: {
            changed.value = true
        }
        let stream = client.watchIsFetching()
        let streamStarted = Box(false)
        let collected = Task { () -> [Int] in
            var values: [Int] = []
            for await value in stream {
                values.append(value)
                streamStarted.value = true
                if values.contains(1) && value == 0 { break }
            }
            return values
        }
        await waitUntil { streamStarted.value }

        let options = QueryOptions<Int>(queryKey: ["n"], queryFn: { _ in
            try await latch.wait()
            return 1
        })
        await client.prefetchQuery(QueryOptions<Int>(queryKey: ["m"], queryFn: { _ in 0 }))
        let fetch = Task { try await client.fetchQuery(options) }
        await waitUntil { latch.waiterCount == 1 }
        XCTAssertEqual(client.isFetching(), 1)
        XCTAssertEqual(client.isFetching(QueryFilters(queryKey: ["m"])), 0)
        XCTAssertTrue(changed.value, "SwiftUI-style observation sees the change")
        latch.open()
        _ = try? await fetch.value
        XCTAssertEqual(client.isFetching(), 0)
        let values = await collected.value
        XCTAssertEqual(values.first, 0)
        XCTAssertEqual(values.last, 0)
        XCTAssertTrue(values.contains(1))

        let mutationLatch = Latch()
        let observer = MutationObserver(client: client, options: MutationOptions<Int, Int, Void>(mutationKey: ["save"], mutationFn: { value, _ in
            try await mutationLatch.wait()
            return value
        }))
        let mutatingChanged = Box(false)
        withObservationTracking {
            _ = client.isMutating()
        } onChange: {
            mutatingChanged.value = true
        }
        observer.mutate(1)
        await waitUntil { mutationLatch.waiterCount == 1 }
        XCTAssertEqual(client.isMutating(), 1)
        XCTAssertEqual(client.isMutating(MutationFilters(mutationKey: ["other"])), 0)
        XCTAssertTrue(mutatingChanged.value)
        mutationLatch.open()
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(client.isMutating(), 0)
    }

    func test_B26_imperativeFetchesDefaultToNoRetry() async {
        let clock = ManualQueryClock()
        let client = QueryClient(clock: clock)
        let attempts = Counter()
        let failing = QueryOptions<Int>(queryKey: ["fail"], queryFn: { _ in
            attempts.increment()
            throw TestError()
        })
        _ = try? await client.fetchQuery(failing)
        XCTAssertEqual(attempts.value, 1, "D13: fetchQuery defaults to retry 0")
        await client.prefetchQuery(failing)
        XCTAssertEqual(attempts.value, 2)
        _ = try? await client.ensureQueryData(failing)
        XCTAssertEqual(attempts.value, 3)

        var retried = failing
        retried.retry = 1
        retried.retryDelay = 0
        _ = try? await client.fetchQuery(retried)
        XCTAssertEqual(attempts.value, 5, "explicit retry is kept")

        client.setQueryDefaults(["fail"], QueryDefaults(retry: 2, retryDelay: 0))
        _ = try? await client.fetchQuery(failing)
        XCTAssertEqual(attempts.value, 8, "query defaults are kept")
    }

    func test_B10_mountAndUnmountAreIdempotent() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: countingOptions(["n"], counter: counter) { $0 })
        observer.subscribe()
        await waitUntil { counter.value == 1 }
        env.client.unmount()
        env.client.unmount()
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await settle()
        XCTAssertEqual(counter.value, 1, "D08: no refetch on focus after unmount")
        env.client.mount()
        env.client.mount()
        env.focus.setFocused(false)
        env.focus.setFocused(true)
        await waitUntil { counter.value == 2 }
        await settle()
        XCTAssertEqual(counter.value, 2, "mounting twice listens once")
    }
}
